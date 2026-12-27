#pragma once
#import "SGVisualMode.h"

// One shade and one legible highlight per mode, shared by both glass bars.
typedef struct {
    NSInteger shade, ink;
} SGCinemaBarPalette;

static inline SGCinemaBarPalette SGCinemaBarColors(SGVisualMode mode) {
    static const SGCinemaBarPalette colors[SGModeCount] = {
        [SGModeAeroDay]       = {0x182332, 0xC0E9FF},
        [SGModeAeroNight]     = {0x121C2B, 0xBEDDFF},
        [SGModePixelCity]     = {0x221B2E, 0xFFE2A3},
        [SGModeBubbles]       = {0x13232F, 0xB7F3EE},
        [SGModeAurora]        = {0x152322, 0xAFEBDC},
        [SGModeSundown]       = {0x281C1A, 0xFFDCB5},
        [SGModeLunaXP]        = {0x152036, 0xD1F5BD},
        [SGModeTokyoStereo]   = {0x152322, 0xB5F1DE},
        [SGModeNightCity]     = {0x221B28, 0xF2D2EB},
        [SGModePeriapsis]     = {0x191A20, 0xEFDECA},
        [SGModeDigitalRain]   = {0x14201C, 0xBDECCF},
        [SGModeAfterHours]    = {0x192023, 0xF7CDBE},
        [SGModeLastRide]      = {0x17201D, 0xCBE7D6},
        [SGModeNightWatch]    = {0x131D2B, 0xBBDFFF},
        [SGModeTwistContest]  = {0x241C25, 0xF6D3DA},
        [SGModeTheSignal]     = {0x221E1D, 0xFBD6BC},
        [SGModeBlueSession]   = {0x201D29, 0xE0D4F1},
        [SGModeBlackout]      = {0x1D1A27, 0xDCC8F5},
        [SGModeOctoberFlight] = {0x191E2C, 0xF7E2B4},
        [SGModeSixthStation]  = {0x192329, 0xC6E8F4},
        [SGModeJellyfishJam]  = {0x142429, 0xB3F3ED},
        [SGModeWingsOfLight]  = {0x281C27, 0xF8D2E7},
        [SGModeWildfire]      = {0x221B18, 0xF6D2A6},
        [SGModeLastFloor]     = {0x241E1C, 0xEED9C2},
        [SGModeCaravan]       = {0x221D18, 0xEFD2AA},
        [SGModeTimeSignal]    = {0x151D29, 0xC3E9FB},
        [SGModeArrakis]       = {0x261F1B, 0xF8DCB0},
        [SGModeTotem]         = {0x211F1E, 0xEFDECB},
    };
    return colors[mode];
}

// The first three films already ship with their own scenes. Only the
// remaining films need the mode-specific reflection program.
static inline NSString *SGCinemaBarEffect(SGVisualMode mode) {
    switch (mode) {
        case SGModeNightCity: return @"spotifix.tab.city";
        case SGModePeriapsis: return @"spotifix.tab.periapsis";
        case SGModeDigitalRain: return @"spotifix.tab.rain";
        default: return SGModeCinema(mode) ? @"spotifix.tab.film" : nil;
    }
}
