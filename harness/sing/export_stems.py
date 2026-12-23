# /// script
# requires-python = "==3.11.*"
# dependencies = [
#     "numpy==1.26.4",
#     "packaging==25.0",
#     "safetensors==0.6.2",
#     "torch==2.2.2",
#     "coremltools==9.0; sys_platform == 'darwin'",
# ]
# ///
"""uv run harness/sing/export_stems.py <Retrine.bundle> (macOS), or --check anywhere.

HiDolen/Mini-BS-RoFormer-18M (MIT). Fetch only hash-checked tensor data. Both Mac
runner architectures have these wheels. Match export_light.py's STFT, complex
packing, register tokens and overflow-safe RMSNorm. Split the three masks from
one encoder pass. Echo Stage derives Other after resampling and overlap-add.
"""
import argparse
import hashlib
import math
from pathlib import Path
import subprocess
import sys
import tempfile
import urllib.request

import numpy as np
from safetensors.torch import load
import torch
import torch.nn.functional as F

REPO = "HiDolen/Mini-BS-RoFormer-18M"
REV = "d3ff400db0c72c236775ecc82e038f3117e52bf8"
URL = f"https://huggingface.co/{REPO}/resolve/{REV}/model.safetensors"
SHA256 = "61b54904c702c3a4ff52f761bab8ad364554179f493df468439b4fc3a3930d6e"
OUTPUTS = {"vocals_spectrum": 3, "bass_spectrum": 0, "drums_spectrum": 1}
FRAMES = 201


class Stems(torch.nn.Module):
    def __init__(self, tensors):
        super().__init__()
        self.keys = {}
        self.norm_width = {k: t.numel() for k, t in tensors.items() if t.ndim == 1}
        self.probe = False
        self.wide_norm = False
        for name, tensor in tensors.items():
            if name.startswith("mask_estimators.2."):
                continue
            key = name.replace(".", "_")
            self.keys[name] = key
            self.register_buffer(key, tensor)
        n = sum(k.startswith("model.band_split.") and k.endswith(".1.weight") for k in tensors)
        self.widths = [tensors[f"model.band_split.to_features.{i}.1.weight"].shape[1] for i in range(n)]
        assert sum(self.widths) == 4100
        for name, length in (("time", FRAMES), ("freq", n)):
            angles = torch.arange(length).float()[:, None] * tensors["model.rotary_emb.inv_freq"][None, :]
            angles = F.pad(torch.cat((angles, angles), -1), (0, 0, 0, 4))
            self.register_buffer(name + "_cos", angles.cos())
            self.register_buffer(name + "_sin", angles.sin())

    def weight(self, key):
        return getattr(self, self.keys[key])

    def norm(self, x, key):
        # LayerNorm([x, -x]) has zero mean, so its first half is RMSNorm(x).
        # In half precision include eps in the vector before scaling. A
        # register row can be all zeros and late residuals can exceed 27000.
        weight = self.weight(key + ".weight")
        width = self.norm_width[key + ".weight"]
        if self.wide_norm:
            pair = torch.cat((x, -x), dim=-1)
            return F.layer_norm(pair, (2 * width,), eps=1e-6)[..., :width] * weight
        padded = F.pad(x, (0, 1), value=0.001 * math.sqrt(width))
        scaled = padded / (padded.abs().amax(dim=-1, keepdim=True) * 0.25)
        pair = torch.cat((scaled, -scaled), dim=-1)
        unit = F.layer_norm(pair, (2 * (width + 1),), eps=0.0)
        return unit[..., :width] * (weight * math.sqrt(width / (width + 1)))

    def linear(self, x, key):
        bias = self.weight(key + ".bias") if key + ".bias" in self.keys else None
        return F.linear(x, self.weight(key + ".weight"), bias)

    def layer(self, x, key, cos, sin, probes):
        batch, length, dim = x.shape
        h = self.norm(x, key + "input_layernorm")

        def head(name, count):
            y = self.linear(h, key + "self_attn." + name + "_proj").reshape(batch, length, count, 32).transpose(1, 2)
            if name != "v":
                y = y * cos + torch.cat((-y[..., 16:], y[..., :16]), dim=-1) * sin
            return y if count == 8 else y.repeat_interleave(2, dim=1)

        q, k, v = head("q", 8), head("k", 4), head("v", 4)
        logits = torch.matmul(q * (32 ** -0.5), k.transpose(-1, -2))
        scores = torch.softmax(logits - logits.amax(dim=-1, keepdim=True), dim=-1)
        out = torch.matmul(scores, v).transpose(1, 2).reshape(batch, length, dim)
        if self.probe and key == "model.layers.0.0.layers.0.":
            probes.extend((h, q, k, v, scores[:, :, 0], out))
        x = x + self.linear(out, key + "self_attn.o_proj")
        h = self.norm(x, key + "post_attention_layernorm")
        gate = F.gelu(self.linear(h, key + "mlp.gate_proj")) * self.linear(h, key + "mlp.up_proj")
        return x + self.linear(gate, key + "mlp.down_proj")

    def forward(self, spectrum):
        x = spectrum.permute(0, 2, 1, 3).reshape(FRAMES, 4100)
        bands = []
        for i, band in enumerate(torch.split(x, self.widths, dim=-1)):
            key = f"model.band_split.to_features.{i}."
            bands.append(self.linear(self.norm(band, key + "0"), key + "1"))
        h = torch.stack(bands, 1)
        n = len(bands)
        top = torch.cat([h, torch.zeros(FRAMES, 4, 256)], dim=1)
        bottom = torch.cat([torch.zeros(4, n, 256), self.weight("model.register_tokens")], dim=1)
        h = torch.cat([top, bottom], dim=0)
        probes = [h] if self.probe else []
        for i in range(8):
            h = self.layer(h.transpose(0, 1), f"model.layers.{i}.0.layers.0.", self.time_cos, self.time_sin, probes)
            if self.probe:
                probes.append(h)
            h = self.layer(h.transpose(0, 1), f"model.layers.{i}.1.layers.0.", self.freq_cos, self.freq_sin, probes)
            if self.probe:
                probes.append(h)
        h = self.norm(h[:FRAMES, :n], "model.final_norm")
        if self.probe:
            return (*probes, h)
        sr, si = spectrum[..., 0], spectrum[..., 1]
        result = []
        for stem in OUTPUTS.values():
            masks = [self.linear(h[:, i], f"mask_estimators.{stem}.to_freq_mlps.{i}") for i in range(n)]
            mask = torch.cat(masks, dim=-1).reshape(1, FRAMES, 2050, 2).permute(0, 2, 1, 3)
            mr, mi = mask[..., 0], mask[..., 1]
            result.append(torch.stack([sr * mr - si * mi, sr * mi + si * mr], dim=-1))
        return tuple(result)


def compare(expected, actual, minimum):
    failed = []
    for name, ref, output in zip(OUTPUTS, expected, actual, strict=True):
        assert ref.shape == output.shape == (1, 2050, FRAMES, 2)
        power = float(ref.square().sum())
        snr = 10 * np.log10(power / max(float((ref - output).square().sum()), 1e-30))
        print(f"{name} energy {power:.2f}, SNR vs float32 {snr:.1f} dB, invalid {int((~output.isfinite()).sum())}")
        if not np.isfinite(snr) or snr < minimum or power <= 0:
            failed.append(name)
    if failed:
        raise ValueError(f"Unusable {failed}")


def weights(hub):
    if hub:
        from huggingface_hub import hf_hub_download
        raw = Path(hf_hub_download(REPO, "model.safetensors", revision=REV, token=False)).read_bytes()
    else:
        with urllib.request.urlopen(URL, timeout=120) as response:
            raw = response.read(71609409)
    if hashlib.sha256(raw).hexdigest() != SHA256:
        raise ValueError("Unexpected Mini-BS-RoFormer weights")
    return raw


@torch.no_grad()
def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundle", nargs="?", type=Path)
    parser.add_argument("--check", action="store_true", help="Run the portable trace check only")
    parser.add_argument("--hub", action="store_true", help="Fetch weights with huggingface_hub")
    args = parser.parse_args()
    if not args.check and not (args.bundle and args.bundle.is_dir()):
        parser.error("Pass the path to Retrine.bundle")
    torch.set_num_threads(2)
    raw = weights(args.hub)
    model = Stems(load(raw)).eval()
    torch.manual_seed(1)
    t = torch.arange(88200).float() / 44100
    mix = 0.15 * torch.sin(2 * torch.pi * 65 * t) + 0.1 * torch.sin(2 * torch.pi * 440 * t)
    audio = mix + 0.05 * torch.randn(2, len(t)) * torch.exp(-20 * (t % 0.5))
    stft = torch.stft(audio, 2048, 441, window=torch.hann_window(2048), return_complex=True)
    spectrum = torch.view_as_real(stft).permute(1, 0, 2, 3).reshape(1, 2050, FRAMES, 2).contiguous()
    model.wide_norm = True
    expected = model(spectrum)
    wide = torch.jit.trace(model, spectrum, check_trace=False)
    model.wide_norm = False
    traced = torch.jit.trace(model, spectrum, check_trace=False)
    compare(expected, traced(spectrum), 50)
    if args.check:
        return
    # Trace before loading the Core ML runtime. Re-entering the JIT tracer
    # after predictions is unreliable on Intel macOS.
    model.probe = True
    debug = torch.jit.trace(model, spectrum, check_trace=False)
    probe_names = ["bands", "norm", "queries", "keys", "values", "scores", "attended"]
    probe_names += [f"{axis}_{i}" for i in range(8) for axis in ("time", "frequency")] + ["final"]
    probes = debug(spectrum)
    model.probe = False

    import coremltools as ct

    def convert(graph, precision, probe=False):
        names = probe_names if probe else list(OUTPUTS)
        package = ct.convert(
            graph,
            inputs=[ct.TensorType(name="spectrum", shape=tuple(spectrum.shape), dtype=np.float32)],
            outputs=[ct.TensorType(name=name, dtype=np.float32) for name in names],
            convert_to="mlprogram", minimum_deployment_target=ct.target.iOS18,
            compute_precision=precision, skip_model_load=True,
        )
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            path = folder / "EchoStems.mlpackage"
            package.save(str(path))
            subprocess.run(["xcrun", "coremlcompiler", "compile", path, folder], check=True)
            np.save(folder / "spectrum", spectrum.numpy())
            subprocess.run([sys.executable, str(Path(__file__).resolve()), "--predict", tmp], check=True)
            with np.load(folder / "outputs.npz") as predicted:
                if probe:
                    for name, ref in zip(names, probes, strict=True):
                        got = predicted[name]
                        delta = np.abs(ref.numpy() - got)
                        print(f"Probe {name}, invalid {int((~np.isfinite(got)).sum())}/{got.size}, max error {np.max(delta)}", flush=True)
                    return
                compare(expected, [torch.from_numpy(predicted[name]) for name in OUTPUTS], 12)
            with np.load(folder / "silence.npz") as silence:
                if any(np.any(silence[name]) for name in OUTPUTS):
                    raise ValueError("Nonzero or invalid output for silence")
            import shutil
            shutil.copytree(folder / "EchoStems.mlmodelc", args.bundle / "EchoStems.mlmodelc")

    try:
        convert(traced, ct.precision.FLOAT16)
    except (ValueError, RuntimeError, NotImplementedError, subprocess.CalledProcessError) as error:
        print(f"{error}. Verifying wide LayerNorm.", flush=True)
        try:
            convert(wide, ct.transform.FP16ComputePrecision(op_selector=lambda op: op.op_type != "layer_norm"))
        except ValueError:
            convert(debug, ct.precision.FLOAT16, probe=True)
            convert(debug, ct.precision.FLOAT32, probe=True)
            raise
    if not (args.bundle / "EchoStems.mlmodelc" / "model.mil").is_file():
        raise FileNotFoundError("Core ML compilation did not produce EchoStems")


def predict(folder):
    # Validate the compiled artifact in an isolated process and avoid loading
    # the PyTorch weights or converting another graph while Core ML is live.
    import coremltools as ct
    package = ct.models.CompiledMLModel(str(folder / "EchoStems.mlmodelc"), compute_units=ct.ComputeUnit.CPU_ONLY)
    spectrum = np.load(folder / "spectrum.npy")
    outputs = package.predict({"spectrum": spectrum})
    np.savez(folder / "outputs", **outputs)
    if set(outputs) == set(OUTPUTS):
        np.savez(folder / "silence", **package.predict({"spectrum": np.zeros_like(spectrum)}))


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--predict":
        predict(Path(sys.argv[2]))
    else:
        main()
