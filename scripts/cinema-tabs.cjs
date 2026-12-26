// Offline artwork for Spotifix Cinema. Run with Node and sharp 0.35.6.
// Points match the 360 x 62 platter and its 100 x 54 selection at rest.
// Keep the centre of each key clear for arbitrary icons and translated labels.
const sharp = require('sharp')
const path = require('node:path')
const fs = require('node:fs')
const out = path.resolve(__dirname, '../tweak/layout/Library/Application Support/Retrine.bundle/CinemaTabs')
fs.mkdirSync(out, {recursive:true})

let svg, defs, uid, seed, w, h
const rand = () => ((seed = Math.imul(seed, 1664525) + 1013904223 >>> 0) / 4294967296)
const color = c => c.startsWith('url(') || c === 'none' ? c : '#' + c
const add = v => { svg += v }
const rect = (x,y,a,b,c,o=1,r=0) => add(`<rect x="${x}" y="${y}" width="${a}" height="${b}" rx="${r}" fill="${color(c)}" opacity="${o}"/>`)
const oval = (x,y,a,b,c,o=1,s='none',t=0) => add(`<ellipse cx="${x}" cy="${y}" rx="${a}" ry="${b}" fill="${color(c)}" stroke="${color(s)}" stroke-width="${t}" opacity="${o}"/>`)
const dot = (x,y,r,c,o=1) => oval(x,y,r,r,c,o)
const ring = (x,y,r,c,t=1,o=1) => oval(x,y,r,r,'none',o,c,t)
const shape = (d,c,o=1) => add(`<path d="${d}" fill="${color(c)}" opacity="${o}"/>`)
const stroke = (d,c,t=1,o=1,dash='none') => add(`<path d="${d}" fill="none" stroke="${color(c)}" stroke-linecap="round" stroke-linejoin="round" stroke-width="${t}" opacity="${o}" stroke-dasharray="${dash}"/>`)
const line = (x,y,a,b,...args) => stroke(`M${x} ${y}L${a} ${b}`,...args)
function group(transform, draw) {
  add(`<g transform="${transform}">`)
  draw()
  add('</g>')
}
function mirror(draw) {
  draw()
  group(`translate(${w} 0) scale(-1 1)`,draw)
}
function gradient(stops, dir='y') {
  const id = 'g'+uid++
  const kind = dir === 'r' ? 'radialGradient' : 'linearGradient'
  const vector = dir === 'r' ? '' : `x2="${dir==='y'?0:1}" y2="${dir==='x'?0:1}"`
  defs += `<${kind} id="${id}" ${vector}>`
  stops.forEach((entry,i) => {
    const [c,alpha=1,at=i/(stops.length-1)] = entry.split('/')
    defs += `<stop offset="${at}" stop-color="#${c}" stop-opacity="${alpha}"/>`
  })
  defs += `</${kind}>`
  return `url(#${id})`
}
const bg = (...stops) => rect(0,0,w,h,stops.length===1?stops[0]:gradient(stops))
function glow(x,y,a,b,c,o=1) {
  oval(x,y,a,b,gradient([c,c+'/0.42',c+'/0'],'r'),o)
}
function neon(d,c,t=1,o=1) {
  for (const [width,alpha] of [[10,.055],[6,.11],[3,.24],[1,1]]) stroke(d,c,width*t,o*alpha)
  stroke(d,'fffbed',t*.36,o*.95)
}
function star(x,y,r,c,o=1,n=5,inner=.44) {
  let d = ''
  for(let i=0;i<2*n;i++) {
    const a = i*Math.PI/n, l = i%2?r*inner:r
    d += `${i?'L':'M'}${x+l*Math.sin(a)} ${y-l*Math.cos(a)}`
  }
  shape(d+'Z',c,o)
}
function specks(count,c='ffffff',size=.65,maxY=h) {
  for(let i=0;i<count;i++) dot(rand()*w,rand()*maxY,.14+size*rand(),c,rand()*.64+.1)
}
function rim(r,c,t=1,o=1,pad=1.7) {
  add(`<rect x="${pad}" y="${pad}" width="${w-2*pad}" height="${h-2*pad}" rx="${Math.max(0,r-pad)}" fill="none" stroke="${color(c)}" stroke-width="${t}" opacity="${o}"/>`)
}
function rain(n,c,dx,opacity) {
  for(let i=0;i<n;i++){
    const x=rand()*w,y=rand()*h,z=rand()*12
    line(x,y,x+dx*z,y+z,c,.24+rand()*.38,opacity*rand())
  }
}
function city(base,depth,body,lights) {
  for(let x=-5;x<w;) {
    const a=4+rand()*14,b=base-depth*(.1+rand()*.9)
    rect(x,b,a,h,body)
    if(rand()<.43) {
      rect(x+a*.35,b-3,a*.38,4,body)
      line(x+a*.5,b-7,x+a*.5,b,body,.7)
      dot(x+a*.5,b-7,.65,lights[0],.9)
    }
    for(let y=b+2;y<base+6;y+=2.3)
      for(let j=x+1;j<x+a-1;j+=2.6)
        if(rand()<.32) rect(j,y,1.5,.68,lights[(rand()*lights.length)|0],rand()*.72)
    x+=a+rand()
  }
}

const designs = {}

// The bridge in rain. The selection is the violet hologram, with RGB scan lines.
designs.NightCity = [
  () => {
    bg('180e32','433172','0a1028')
    glow(100,19,158,59,'f23292',.92)
    glow(270,23,120,60,'2684c5',.9)
    city(52,39,'27183e',['ff4bd6','609afa'])
    for(const [x,b,c] of [[15,6,'00dcff'],[97,3,'ff389c'],[108,15,'f962db'],[174,10,'b250f4'],[261,4,'50ccff'],[337,16,'ff278e']]) {
      rect(x-3,b,8,46,'120f24')
      neon(`M${x} ${b+2}v28`,c,1.4)
      for(let i=0;i<7;i++) rect(x+2,b+4+3*i,1,1,c)
    }
    city(62,28,'090c1e',['fc54bc','16aefe','ffe4d8'])
    rain(580,'b4e3ff',-.22,.29)
    shape('M0 45Q160 74 360 45V62H0Z','050615')
    neon('M0 46Q160 73 360 46','f449c5',1,.9)
    stroke('M0 50Q160 76 360 50','49c5ff',.8,.8)
  },
  () => {
    bg('b32186','551047','241338')
    mirror(()=>{
      glow(1,22,32,36,'ff2bac',.88)
      for(let j=0;j<3;j++) stroke(`M${29+j*3} ${2+j*2}C${-6+j*3} 4 ${-6+j*3} 50 ${29+j*3} ${52-j*2}`,'ff92f8',1.1,.65-j*.2)
    })
    for(let j=0;j<h;j+=1.6) rect(0,j,w,.45,'f785df',.23)
    // The memory of a carved horse on the left, a baseline trace on the right.
    group('translate(11 16) scale(.86)',()=>{
      shape('M0 7Q5 4 10 6L14 0L19 3L20 6L15 5L14 12L16 19H13L10 13H6L4 19H1L3 11L0 14Z','ffb7e2',.96)
      stroke('M4 9L10 12L14 5M5 9L7 6','a52666',.8)
    })
    for(let j=0;j<9;j++){
      const amp=[2,4,8,3,14,6,10,3,2][j]
      rect(74+j*1.76,24-amp*.5,1,amp,'ffd8f4',.94)
    }
    rim(27,gradient(['ffe6f5','ff67cf','8c99ff'],'x'),1.4)
    glow(31,3,26,3,'ffdafa',.95)
    glow(73,51,25,4,'6ee9ff',.85)
  }
]

// A lensing black hole and the minute track of a watch.
designs.Periapsis = [
  () => {
    bg('080a10','28272c','070911')
    specks(480,'ffedd4',.6)
    group('rotate(-7 180 29)',()=>{
      glow(180,29,162,22,'d79861',.51)
      glow(180,29,54,53,'ecab60',.75)
      dot(180,30,22,'050509')
      for(let i=0;i<18;i++) {
        const r=20+i*.46
        stroke(`M${180-r} 30a${r} ${r} 0 0 1 ${2*r} 0`,'ffe6b8',.72,rand()*.85)
        oval(180,30,40+i*6,1+i*.24,'none',rand()*.58,'ffc08d',.58)
      }
      glow(180,30,189,6,'fff2d8')
      stroke('M-5 30Q180 26 365 30','ffeaca',.95)
      stroke('M154 31Q181 70 206 31','ffc88d',1,.8)
    })
    for(let x=0;x<w;x+=6) rect(x,0,.65,x%30?2.4:5,'ebd9c0',.65)
  },
  () => {
    bg('fff8de','e3dac8','a99c8a')
    rim(5,'736249',.85)
    // STAY, transmitted through the bookshelves.
    let pos=29.5
    for(const c of '... - .- -.--'){
      const len=c==='-'?4:1.3
      if(c!==' ') rect(pos,49.1,len,1.3,'453529',1,.62)
      pos+=len+1.35
    }
    for(let x=5;x<98;x+=2.5) rect(x,1.8,.55,x%10?1.8:3.2,'372f28',.8)
    mirror(()=>{
      for(let j=0;j<20;j++) group(`rotate(${j*18} 0 25)`,()=>rect(12,24.7,j%5?2:5,.65,'584f46'))
      ring(0,25,10,'393330',1.1)
      dot(0,25,8,'2d2b2a')
      stroke('M0 25L6 20','ffd499',1.25)
    })
  }
]

// Columns of invented terminal glyphs, with the active cell in reverse video.
function code(x,y,c,o) {
  const marks=['M0 0h3v2H0v2h3','M0 0v4h3V1H1','M0 3l3-2M1 0v4','M0 0h3L1 4','M0 1h3M0 3h3M2 0v4','M0 0h3v4H0M0 2h3','M0 2l2 2V0H0']
  group(`translate(${x} ${y})`,()=>stroke(marks[Math.floor(rand()*marks.length)],c,.72,o))
}
designs.DigitalRain = [
  () => {
    bg('010804','031c0a','000904')
    for(let x=2;x<w;x+=6){
      const y=rand()*90-8
      glow(x+1.5,y,6,15,'1eff72',.32)
      for(let j=0;j<11;j++) code(x,y-j*6,j?'19fc61':'c2ffce',j?(.6-j*.05)*rand():.8)
    }
    rect(0,60,w,1,'76fc93',.6)
  },
  () => {
    bg('bfffc5','53fe80','30c963')
    for(let y=0;y<h;y+=2) rect(0,y,w,.75,'014723',.15)
    stroke('M43 2h1v3M48 2h3v3h-3ZM55 2h1v3','063c24',.8)
    mirror(()=>{
      stroke('M16 3H3V14M3 40V51H16','00351b',1.4)
      for(let i=0;i<6;i++) code(8,7+i*6.8,'012712',.78)
      for(let i=0;i<4;i++) code(15,10+i*6.8,'012712',.24)
    })
  }
]

// The Great Erg. Sand ripples follow the crest, with a sandworm breaks the surface beside the sun.
designs.Arrakis = [
  () => {
    bg('6c2815','d77528','fcbd66')
    glow(263,15,70,43,'ffd87a')
    dot(263,18,12,'ffe8ab')
    glow(263,19,31,14,'ffc472',.63)
    shape('M-5 25Q64 3 128 20T240 23Q300 2 365 14V62H-5Z','b6551c')
    shape('M-5 17Q53 47 132 20T245 22Q293 41 366 8V64H-5Z',gradient(['82310e','542313']))
    shape('M-5 44Q34 4 98 33T229 39Q304 6 366 37V64H-5Z','471805')
    shape('M-5 50Q79 17 175 47T365 26V65H-5Z',gradient(['bc5515','301209']))
    for(let i=0;i<9;i++) stroke(`M0 ${48+i*2.7}Q91 ${16+i*2.55} 175 ${46+i*2.6}T365 ${25+i*2.6}`,'ffca76',.62,i?.27:.94)
    specks(150,'ffcf89',.32)
  },
  () => {
    bg('ffdfa0','e7a354','ffca7f')
    dot(14,16,7,'fff2ba')
    dot(85,18,10,'69270d')
    for(let j=0;j<54;j++) group(`rotate(${j*360/54} 85 18)`,()=>shape(`M84.45 8L85 ${11+rand()*3}L85.55 8Z`,'ffcf7c',.9))
    ring(85,18,10,'ab5b20',1.3)
    for(let i=0;i<12;i++) stroke(`M-3 ${39+i*1.6}Q10 ${23+i*1.5} 31 ${35+i*1.8}T102 ${22+i*2}`,'974912',.67,.28)
    shape('M74 54Q94 48 102 25V54Z','984016',.72)
    specks(110,'e9973e',.2)
  }
]

// Three time circuits, with a pair of seven-segment eights.
designs.TimeSignal = [
  () => {
    bg('392b20','141514','392e23')
    for (let k=0;k<3;k++){
      const y=k*20+2, c=['ff3d19','50ff79','ffb00b'][k]
      rect(3,y,354,18,'080807',1,2)
      const date=['11051955','10261985','10212015'][k]
      for(let x=6,i=0;x<356;x+=14,i++) {
        rect(x,y+1,11,16,c,.09,1)
        group(`translate(${x+2} ${y+2.6}) skewX(-5)`,()=>digit(c,.24+rand()*.25,date[i%8]))
      }
      for(const x of [15,96,180,264,345]) {
        rect(x-6,y,12,17,'080906')
        dot(x,y+8,2,c)
        glow(x,y+8,8,9,c,.52)
        dot(x-.5,y+7.5,.8,'fff6c4')
      }
    }
  },
  () => {
    bg('10271b','04170d','08261a')
    rim(2,'56f491',.9,.96)
    mirror(()=>{
      rect(5,5,11,2,'45ff83')
      rect(5,47,11,2,'45ff83')
    })
    for(let x of [9,84]){
      glow(x+3,24,13,15,'2bff53',.34)
      group(`translate(${x} 18)`,()=>digit('80ff9c',1))
    }
  }
]
function digit(c,o,n=8) {
  const segments=['M1 0h5','M7 1v4','M7 7v4','M1 12h5','M0 7v4','M0 1v4','M1 6h5']
  const mask=[63,6,91,79,102,109,125,7,127,111][n]
  stroke(segments.filter((_,i)=>mask&(1<<i)).join(''),c,1.25,o)
}

// Nested perspective in the rotating hotel corridor, anchored by a brass top.
designs.Totem = [
  () => {
    bg('081319')
    for(let j=0;j<14;j++){
      const a=212*Math.pow(.802,j), b=a*.31
      group(`translate(180 30) rotate(${j*6-19})`,()=>{
        rect(-a,-b,2*a,2*b,j%2?'182b30':'102127')
        shape(`M${-a} ${-b}H${a}L${a*.72} 0H${-a*.72}Z`,gradient(['896b4d','2e3333']))
        for(let i of [-1,1]){
          line(i*a,-b,i*a,b,'e4b57d',1,.85)
          line(i*a*.96,-b,i*a*.96,b,'060c0e',2)
          rect(i*a*.84-1,-b*.6,2,b*.4,'f9d292',.96)
          glow(i*a*.84,-b*.5,a*.13,b*.58,'ffc576',.76)
        }
        rect(-a,-b,2*a,.8,'e5bf89',.78)
        rect(-a,b-2,2*a,1,'d1bfa0',.52)
      })
    }
  },
  () => {
    bg('394952','15232a','071215')
    rim(5,'edbc8e',1,.7)
    const brass=gradient(['855335','fff5ca','cd8041','6f3b25'],'x')
    mirror(()=>{
      glow(14,23,20,18,'f8b574',.22)
      group('translate(14 20) rotate(12)',()=>{
        shape('M0 11L-1 7L-9 1Q-8 -3 -2 -4L-1 -10H1L2 -4Q8 -3 9 1L1 7Z',brass)
        oval(0,1,9,1.8,'none',1,'ffdeb7',.7)
      })
      oval(12,32,10,1.25,'none',.64,'e7b382',.7)
    })
  }
]

// SoHo after midnight. A neon clock ticks past the last subway fare.
designs.AfterHours = [
  () => {
    bg('130f1a','311321','07191e')
    for(let x=-10;x<360;x+=42) {
      rect(x,3,39,55,'060f16',1,5)
      for(let y=9;y<54;y+=4) line(x+2,y,x+37,y,'8f384d',.65,.55)
      line(x+2,2,x+2,60,'55404c',.9)
    }
    for(let x of [7,91,175,259,343]) {
      for(let i=-1;i<=1;i++) neon(`M${x+i*6-2} 19l7 9-7 9`,i===0?'ff385b':'c82a4b',1.4)
      glow(x,28,21,31,'fa1635',.24)
    }
    rain(600,'bbfaff',-.2,.26)
    neon('M0 5H360','ff2853',1.4)
    neon('M0 58H360','23dac5',1)
  },
  () => {
    bg('0a3a38','061b20','0f3435')
    rim(11,'0ad7c6',2,.75)
    rim(11,'bafffa',.6)
    mirror(()=>{
      glow(0,23,24,27,'1ffff0',.28)
      ring(2,21,16,'44e2ce',.8)
      for(let j=0;j<12;j++) group(`rotate(${30*j} 2 23)`,()=>rect(1.5,8,1,2.5,'74eddf'))
    })
    neon('M2 12V23L10 28','ff4a60',1.2)
    neon('M98 11V23L89 20','ff4a60',1.2)
  }
]

// A motorcycle cutting through the green tunnel, twin tail lamps in the mirrors.
designs.LastRide = [
  () => {
    bg('05432e','061a13','10160e')
    glow(189,29,168,35,'0dae75',.61)
    for(let j=0;j<18;j++){
      const a=7*Math.pow(1.24,j)
      oval(180,40,a*2,a,'none',.52,'69b98a',.35+a*.026)
    }
    mirror(()=>{
      shape('M-2 0H44L177 31L0 6Z','b2ffbe',.86)
      for(let i=0;i<6;i++) line(-3,14+4*i,175,31,'62ff97',.4+rand(),.57)
      shape('M0 41L176 31L0 62Z','04100c')
      neon('M-6 44L175 31','ff3c1c',1.45)
      neon('M0 57L165 33','d78912',.86)
    })
    rect(174,27,12,7,'020d09',1,3)
    dot(179,31,1.6,'ff5539')
  },
  () => {
    bg('135b3d','06251d','05211b')
    rim(23,'69da87',1,.8)
    mirror(()=>{
      glow(11,27,15,22,'fe290b',.62)
      for(let i=0;i<3;i++) neon(`M${8+i*5} 31l6 -12`,'ff562e',1.6)
      stroke('M23 5Q5 6 5 24','ccffad',1.1,.8)
    })
  }
]

// Blue-hour Los Angeles seen through the panes of the empty beach house.
designs.NightWatch = [
  () => {
    bg('040d22','1a4078','518ec2','122440')
    glow(236,31,170,21,'64c2fa',.45)
    city(46,24,'142444',['aedaff','ffd4a5'])
    city(53,20,'071229',['7db5ff','ffe5a9','ffffff'])
    for(let i=0;i<285;i++){
      let x=rand()*w,y=43+rand()*12,c=rand()<.26?'ffb96b':'caf1ff'
      glow(x,y,3,1.6,c,.38)
      dot(x,y,.72,c,.7)
    }
    for(let x of [12,96,180,264,348]){
      rect(x-3,0,5,62,'060c16')
      rect(x+2,0,1,62,'83bbdb',.48)
    }
    rect(0,55,w,7,'020913')
    line(0,55,360,55,'5197ce',.8)
  },
  () => {
    bg('204777','0d233e','071322')
    rim(6,'70bfff',.8)
    mirror(()=>{
      glow(12,28,14,27,'3596ff',.56)
      shape('M0 43L27 0H33L7 50Z','82bcff',.18)
      neon('M5 27H21','76caff',.84)
      for(let i=0;i<3;i++) dot(9+i*4,27,1.1,'ecfcff')
      stroke('M5 7V16M5 38V47','b2e7ff',1.1)
    })
  }
]

// Jack Rabbit Slim's. The selector is a backlit jukebox button.
designs.TwistContest = [
  () => {
    bg('4b1226','8a1638','280c1b')
    for(let x=-22;x<w;x+=11) shape(`M${x} 11l5.5 16-5.5 16-5.5-16Z`,'401123',.92)
    for(let x=-12;x<w+12;x+=12) {
      rect(x,51,12,5,'1c111b')
      rect(x,56,12,6,'1c111b')
      rect(x,51,6,5,'ffefd5')
      rect(x+6,56,6,6,'ffefd5')
    }
    for(let x=3;x<w;x+=8){
      glow(x,5,6,6,'ffb11f',.69)
      dot(x,5,1.55,'fff4ae')
    }
    neon('M0 9H360','ff487b',1.3)
    neon('M0 50H360','ffc454',1)
    for(let x=12;x<w;x+=84) {
      star(x,27,12,'f64b51',1,4,.27)
      star(x,27,7,'ffde9d',1,4,.32)
    }
  },
  () => {
    bg('fffad5','ffe3a6','eca64a')
    rim(14,'ac2941',1.7,.9,3)
    rim(14,'fff8c2',1,1,1)
    mirror(()=>{
      star(14,21,7.8,'ae1635')
      for(let j=0;j<3;j++) rect(5,30+j*2.4,15-j*3.4,1.2,'b32139')
    })
    rect(20,5,60,1.35,'fffce7',.9,1)
  }
]

// The searchlight behind Gotham's skyline.
designs.TheSignal = [
  () => {
    bg('4d0708','e23810','450909')
    glow(180,22,145,47,'ff8821',.75)
    for(let x of [56,180,283]){
      shape(`M${x-44} 0h40l46 52h-4Z`,'ffac65',.48)
      shape(`M${x-25} 0h20l47 52Z`,'ffd0a0',.2)
    }
    city(55,30,'4c0f0d',['ff8551','ff6136'])
    for(let x of [16,92,172,196,259,334]){
      const y=6+rand()*17
      shape(`M${x-10} 60v-25h3V${y+7}h4L${x} ${y-7}l3 14h4V35h3V60Z`,'1a090a')
      for(let i=-1;i<2;i++) rect(x+i*3, y+11,1,14,'ff5826',.8)
    }
    city(60,19,'10080a',['fb4812','ff9043'])
    rain(760,'ffbaa6',-.24,.33)
  },
  () => {
    bg('7e2816','2d0d0b','170808')
    rim(2,'ff4b1e',1.2)
    mirror(()=>{
      glow(4,24,23,26,'ff661b',.85)
      shape('M0 16Q10 11 26 19Q18 17 20 24Q11 21 10 31Q4 28 0 35Z','100708')
      stroke('M0 16Q10 11 26 19','ffb462',.85)
      for(let j=0;j<4;j++) rect(4+j*3.5,48,2,2,'ed5b25',.86)
    })
  }
]

// Jazz title sequence. Cut-paper panels, piano keys, LP grooves.
designs.BlueSession = [
  () => {
    bg('211127')
    for(const [x,c] of [[-34,'cc3518'],[50,'145276'],[134,'89511a'],[218,'54367c'],[302,'b12527']]){
      group(`translate(${x} 0) skewX(-14)`,()=>{
        rect(0,0,81,62,c)
        for(let i=0;i<5;i++) rect(9+i*5,0,2,62,'151023',.62)
        for(let i=0;i<7;i++) rect(58,i*9+1,20,1.8,'110a1c',.9)
      })
      const a=x+40
      dot(a,24,24,'130b1a')
      for(let j=10;j<24;j+=2) ring(a,24,j,c,.7,.68)
      dot(a,24,9,c)
      dot(a,24,2,'180e22')
    }
    rect(0,51,360,11,'120b1b')
    for(let i=0;i<60;i++) {
      rect(i*6,53,5.4,10,'ffcb7d')
      if(![2,6].includes(i%7)) rect(i*6+4.1,52,3,5.8,'1d0d22')
    }
  },
  () => {
    bg('ffcf59','ff9843')
    mirror(()=>{
      dot(-4,20,20,'230d24')
      for(let j=10;j<20;j+=2) ring(-4,20,j,'e93524',.7,.84)
      dot(-4,20,8,'ff5132')
    })
    shape('M14 2h15L21 9H8ZM65 53h17l6-5H71Z','c72322')
    line(7,11,24,11,'280c21',1.5)
    line(74,49,92,49,'280c21',1.5)
  }
]

// Unit-01 controls: hexagonal barrier, high-voltage stripes, status lamps.
designs.Blackout = [
  () => {
    bg('180d29','38164c','110d1f')
    for(let j=-1;j<5;j++) for(let i=0;i<24;i++) {
      const x=i*17+(j%2)*8.5,y=j*14.7+7
      const d=`M${x} ${y-9.2}l8 4.6v9.2l-8 4.6-8-4.6v-9.2Z`
      shape(d,rand()<.17?'ae3a1c':'582987',.62)
      stroke(d,'e07eff',.65,.45)
    }
    for(let y of [0,56]) {
      rect(0,y,w,6,'0f0a17')
      for(let x=-6;x<360;x+=11) shape(`M${x} ${y}h6l-5 6h-6Z`,'edfa57')
    }
    for(let x=8;x<w;x+=84){
      glow(x,28,14,20,'ff5d12',.78)
      for(let j=0;j<3;j++) stroke(`M${x-6} ${17+j*7}l6 4 6-4`,'ff8637',2)
    }
  },
  () => {
    bg('4d1556','220e2e','150c20')
    rim(2,'ff782a',1.2)
    mirror(()=>{
      shape('M3 4H24L14 8H9V23L3 30ZM3 49V36L9 31V46H11L15 49Z','bdf544')
      for(let j=0;j<3;j++) rect(13,13+j*5,5,3,'ff6729')
      stroke('M24 5L19 8H12V26L5 33','aa70ff',.7)
    })
  }
]

// The Great Pumpkin patch and the looping flight of a little biplane.
designs.OctoberFlight = [
  () => {
    bg('07143d','27366b','894356','fb7f29')
    specks(196,'ffeca1',.77,40)
    for(let x=12;x<w;x+=51) star(x,6+rand()*18,3.2,'ffe98c',1,4,.26)
    dot(279,18,13,'ffda84')
    dot(275,15,12,'253569')
    stroke('M0 22Q32 1 62 18C121 52 111 -8 90 14C66 39 182 25 222 15S267 37 325 11','ffe4b2',1.3,.92,'3 4')
    group('translate(322 12) rotate(-17)',()=>{
      shape('M-7 0L-11 -4H-8L-5 -1L5 -2Q12 -2 10 1L9 3H-7Z','f84824')
      stroke('M-3 -5H7M-3 4H7M-1 -5V4M6 -5V4M11 -4V4','ffe1a4',1)
    })
    for(let j=0;j<2;j++) for(let x=-2;x<365;x+=5+rand()*4){
      const a=rand()*16+6
      shape(`M${x-7} 56L${x} ${54-a+j*6}L${x+8} 58Z`,j?'0a0d21':'1f1534')
    }
    rect(0,55,360,7,'0b1126')
    for(let x=-2;x<w;x+=8+rand()*13){
      const a=rand()*3+2.6
      line(x,58-a,x+1,56-a,'739042',1.6)
      for(let j=-1;j<=1;j++) oval(x+j*a*.57,58,a*.67,a,'ed7019',1,'82220a',.6)
    }
  },
  () => {
    bg('fff0a1','ffcf63','ff9137')
    mirror(()=>{
      for(const [x,y,r] of [[8,14,2],[15,28,3],[23,10,1.4],[10,34,1.2]]) dot(x,y,r,'b96325',.35)
      shape('M-5 42Q5 30 15 37Q22 33 30 40L0 42Z','fff2bc',.86)
      star(17,18,4.5,'fffde2',1,4,.26)
    })
    rim(27,'fff5b6',1.25)
  }
]

// The water railway. Telegraph wires and reflections, a punched paper ticket.
designs.SixthStation = [
  () => {
    bg('315785','7eb0b3','f3c894','39758a/1/.51','163b52')
    dot(220,21,9,'ffe4ac')
    glow(220,22,45,21,'ffe4ac',.74)
    for(let i=0;i<50;i++) oval(rand()*w,rand()*16,rand()*32,rand()*1.5,'fff0cc',rand()*.55)
    shape('M0 28Q10 20 35 26T102 25T207 28T330 24L365 30H0Z','1d4b55')
    for(let i=0;i<220;i++){
      const x=rand()*w,y=31+rand()*28
      line(x,y,x+rand()*16,y,'e3fbf7',rand()*.74,rand()*.62)
    }
    for(let x=10;x<362;x+=84) {
      rect(x,4,2,29,'0f202c')
      rect(x-5,7,12,1.5,'10232f')
      stroke(`M${x-84} 7q42 14 84 0M${x-84} 10q42 14 84 0`,'182731',.78)
      line(x+1,33,x+1,56,'0d3441',1.7,.58)
    }
    rect(0,58,360,5,'102a34')
    for(let x=0;x<w;x+=7) rect(x,60,4,2,'965d41')
    rect(0,59,360,1,'f7bc77')
    for(let x=155;x<355;x+=47) {
      rect(x,47,46,12,'4a171c',1,2.8)
      rect(x,48,46,1.2,'ab4130')
      for(let j=0;j<6;j++) rect(x+3+j*7,51,5,4.5,'ffce7f',.95,1)
      rect(x,57,46,1,'ff7740')
    }
  },
  () => {
    bg('fff9e4','f4e3b5','e3c694')
    specks(260,'c19768',.25)
    mirror(()=>{
      for(let y=1;y<54;y+=4) dot(12,y,.94,'80573b',.77)
      rect(3,4,5,46,'ce5536',.75,1)
      dot(1,27,4.2,'123946')
    })
    group('rotate(-16 83 20)',()=>{
      ring(83,20,9,'be4733',1.5,.73)
      ring(83,20,6.5,'be4733',.72,.8)
      stroke('M82 16l1.5 1.3M79 19H87M81.5 21l-2.3 3M84.5 21l2.3 3','ac351e',1.13)
    })
    for(let y=9;y<32;y+=2.5) rect(16,y,6,rand()+.4,'5a653e')
    line(22,5,78,5,'a77951',.62)
    line(22,49,78,49,'a77951',.62)
  }
]

// Bikini Bottom sky flowers, a school of jellyfish, a porous sponge button.
designs.JellyfishJam = [
  () => {
    bg('008bac','056696','00386f','002451')
    for(const [x,y,a,c] of [[7,10,24,'9fff7a'],[54,45,14,'7df5ff'],[101,18,17,'f8cc37'],[154,51,19,'77ffdf'],[207,8,22,'bc88ff'],[251,37,16,'84ffee'],[319,17,18,'ffb7e3'],[358,52,29,'ffc841']]){
      group(`translate(${x} ${y}) scale(${a/20}) rotate(${x})`,()=>{
        stroke('M-5 -5C-16 -28 12 -23 6 -5C28 -21 26 9 8 3C26 20 -4 27 0 8C-6 23 -29 12 -8 2C-23 3 -27 -20 -5 -5Z',c,2.3,.87)
        ring(0,0,2.4,c,1.7,.85)
      })
    }
    for(let i=0;i<42;i++){
      const x=rand()*360,y=rand()*62,r=1+rand()*4
      ring(x,y,r,'a7ffff',.68,.76)
      dot(x-r*.44,y-r*.44,r*.26,'efffff')
    }
    for (const x of [12,94,178,274,342]) {
      group(`translate(${x} ${17+rand()*18}) rotate(${rand()*40-20})`,()=>{
        for(let i=-1;i<2;i++) stroke(`M${i*5} 3q5 4 0 7t1 8`,'ffa9df',1.48)
        shape('M-10 3Q-11 -9 0 -9Q10 -9 10 3Q0 8 -10 3Z','ff8ed7')
        oval(-2,-4,3,2,'cd2086')
        oval(5,0,2,1.6,'cd2086')
      })
    }
  },
  () => {
    bg('ffff89','ffdd1e','ffbd07')
    mirror(()=>{
      for(const [x,y,r] of [[13,14,4.5],[23,8,1.8],[6,29,2.1],[18,29,3.1],[11,39,2.3],[31,50,2.1],[23,20,1.5]]){
        oval(x,y+1,r,r*.91,'fff89a')
        oval(x,y,r,r*.91,'c79309')
        oval(x+.3,y+.7,r*.84,r*.68,'b8b417')
      }
    })
    rim(27,'fff793',1.1,.88)
  }
]

// The red sea. Shafts of light above the horizon, feathers on the selection.
designs.WingsOfLight = [
  () => {
    bg('190c2d','852446/1/.39','ee7269/1/.54','b70e24/1/.55','450a1f')
    glow(180,29,174,43,'ef603e',.3)
    specks(190,'ffe7fa',.55,29)
    for(let i=0;i<285;i++){
      const x=rand()*360,y=35+rand()*27
      line(x,y,x+rand()*23,y,'ffc6b1',.22+rand()*.64,rand()*.55)
    }
    dot(180,23,17,'200d31')
    ring(180,23,17,'ffe8e2',1)
    for(const [x,y,r] of [[13,22,9],[91,18,12],[180,14,14],[267,20,8],[343,18,10]]) {
      glow(x,y,19,28,'f6c9fc',.31)
      stroke(`M${x} ${y-r*.72}V${y+r*1.9}M${x-r*.48} ${y}h${r*.96}`,'fff5fb',1.9)
    }
    neon('M0 34H360','ffdcc2',.9,.84)
  },
  () => {
    bg('603777','341e49','201332')
    mirror(()=>{
      glow(8,19,22,22,'d496ff',.58)
      for(let j=0;j<6;j++){
        shape(`M25 ${26+j*.62}Q${9+j} ${23+j*1.4} ${2+j} ${4+j*5}Q16 ${j*3.2+18} 25 ${26+j*.62}Z`,'fff2fc',.96-j*.07)
      }
      star(26,14,3,'ffe4fa',1,4,.21)
    })
    rim(25,'f6cdff',.95)
  }
]

// A skirt catching fire at the hem. A miniature gilt portrait frame.
designs.Wildfire = [
  () => {
    bg('100e12','281315','5e1709','ff740a')
    for(let j=0;j<3;j++) for(let i=0;i<46;i++){
      const x=rand()*w,a=rand()*9+2,y=9+j*17+rand()*27
      shape(`M${x-a} 65Q${x-a*2} ${y+15} ${x+a} ${y}Q${x} ${y+12} ${x+a} ${y+22}T${x+a} 65Z`,['8e220d','d23605','ffab1e'][j],.73)
    }
    for(let i=0;i<130;i++){
      const x=rand()*w,y=rand()*54
      line(x,y,x+rand()*2,y-rand()*3,'ffeaa0',rand()*.9+.2,.77)
      glow(x,y,3,4,'ff8b26',.3)
    }
  },
  () => {
    bg('691f12','260f10','411408')
    rim(20,'febb4e',1.3,.95,1)
    rim(20,'ffdf81',.62,.76,3.6)
    // Page 28 of the book in Héloïse's portrait.
    rect(42,0,16,6.6,'5d1f11',1,2)
    stroke('M46 1h3v2h-3v2h3M51 1h3v4h-3ZM51 3h3','ffcf82',.78)
    mirror(()=>{
      stroke('M5 30C3 16 18 7 23 13C28 20 18 23 17 18Q16 15 20 16M7 35Q13 30 15 23Q16 33 9 36Q14 36 12 41','ffbf62',1.1)
      for(let j=0;j<5;j++) group(`rotate(${j*17} 23 28)`,()=>oval(8,21,1,2.9,'ffd481'))
      star(11,25,3.4,'fff2a0',1,4)
    })
  }
]

// Interlocking hexagons from the Overlook corridor. A brass tag for room 237.
designs.LastFloor = [
  () => {
    bg('260f0b')
    for(let row=-1;row<4;row++) for(let x=-26;x<400;x+=36) {
      group(`translate(${x+18*(row%2)} ${row*31+1})`,()=>{
        const d='M0 -18L15.5 -9V9L0 18L-15.5 9V-9Z'
        stroke(d,'e76013',3.5)
        shape('M0 -13L11 -6.4V6.4L0 13L-11 6.4V-6.4Z','a7210e')
        shape('M-4 -16H4V0H-4ZM-4 16H4V8H-4Z','260f0b')
        line(0,-17,0,-2,'e95a12',3.45)
      })
    }
    for(let x=0;x<w;x+=1.6) line(x,0,x,62,'220800',.42,.54)
  },
  () => {
    bg('ffe19a','df914c','ffc46c','d98840','ffa55b')
    for(let i=0;i<110;i++) rect(rand()*100,rand()*54,rand()*34,.26,'fff0be',rand()*.54)
    rim(3,'6f3311',1,.95,3)
    for(let x of [6,94]) for(let y of [6,48]) {
      dot(x,y,1.5,'672c0b')
      line(x-.8,y+.9,x+.8,y-.9,'ffe7aa',.64)
    }
    dot(15,21,4,'4c1b09')
    shape('M14 21H16L18 32H12Z','4c1b09')
    group('translate(82 33) rotate(-90)',()=>{
      stroke('M0 0h5v4H0v4h5M8 0h5v8H8M8 4h5M16 0h5l-4 8','55220e',1.3)
    })
  }
]

// Brass cymbals under stage lights, with crossed sticks and a snare rim.
designs.Caravan = [
  () => {
    bg('080808','2d160e','0c0808')
    for(const [x,y,a] of [[32,4,43],[148,63,49],[229,2,40],[307,60,38],[85,38,30],[190,23,26],[356,22,30]]){
      group(`translate(${x} ${y}) rotate(${x}) scale(1 .84)`,()=>{
        dot(0,0,a,gradient(['fcbd59','6c3d10','1f1006','d68323','452107'],'xy'))
        for(let i=0;i<12;i++) group(`rotate(${i*30})`,()=>shape(`M0 0L-3 ${a-1}H3Z`,'ffcd62',rand()*.25))
        for(let i=8;i<a;i+=1.5) ring(0,0,i,'ffd57b',.34,.62)
        ring(0,0,a,'fde09b',.95)
        dot(0,0,8,gradient(['fcba50','29150f'],'x'))
        dot(0,0,3,'170d09')
        dot(-1,-1,1,'ffe4ac')
      })
    }
  },
  () => {
    bg('573115','21140c','0e0a07')
    rim(5,'e69b3d',1.25)
    mirror(()=>{
      rect(4,6,2,42,'db9047')
      for(let y of [8,39]) rect(3,y,5,7,'eec886',1,1)
      for(let sign of [-1,1]) group(`rotate(${sign*27} 14 20)`,()=>{
        shape('M13 33H15L14.35 8H13.65Z','ffcb76')
        oval(14,7,1,1.8,'ffe5b1')
      })
    })
    for(let x=13;x<92;x+=6) rect(x,2.3,2,2,'ffc567')
  }
]

// A smooth luminance shoulder leaves the highlights vivid along the edges.
// The ink band stays dark even when a narrow tab lands right over a light.
function protectInk(rgb,width,height,mini) {
  const lin = Array.from({length:256},(_,i)=>Math.pow(i/255,2.2))
  for(let y=0;y<height;y++){
    const edge = Math.min(y/3,(height-y)/3)
    const peak = mini ? .096 : .224-.099*Math.min(1,Math.max(0,(y/3-29)/10))
    const amount = Math.min(1, Math.max(0, (edge-4)/5))
    for(let i=y*width*3;i<(y+1)*width*3;i+=3){
      const l = lin[rgb[i]]*.2126+lin[rgb[i+1]]*.7152+lin[rgb[i+2]]*.0722
      if(l < peak*.56) continue
      const target=peak*(1-.44*Math.exp(-(l/peak-.56)/.44))
      const factor=1+amount*(Math.pow(target/l,1/2.2)-1)
      for(let j=i;j<i+3;j++) rgb[j]=Math.round(rgb[j]*factor)
    }
  }
}

async function render(name,part,draw,widthPt,heightPt) {
  svg=defs=''
  uid=0
  seed=617
  w=widthPt
  h=heightPt
  draw()
  const width=w*3, height=h*3
  const image=Buffer.from(`<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" viewBox="0 0 ${w} ${h}"><defs>${defs}</defs>${svg}</svg>`)
  const rgb=await sharp(image).removeAlpha().raw().toBuffer()
  if(part==='' || part==='-Mini') protectInk(rgb,width,height,part==='-Mini')
  await sharp(rgb,{raw:{width,height,channels:3}}).png({palette:true,colours:256,dither:.16,effort:8})
    .toFile(path.join(out,name+part+'.png'))
}
async function main() {
  const mini=require('./cinema-mini.cjs')({rand,rect,oval,dot,ring,shape,stroke,line,group,
    mirror,gradient,bg,glow,neon,star,specks,rim,rain,city,code,digit})
  for(const [name,[bar,key]] of Object.entries(designs)) {
    if(!process.argv.includes('--mini-only')) {
      await render(name,'',bar,360,62)
      await render(name,'-Key',key,100,54)
    }
    const [face,dial]=mini[name]
    await render(name,'-Mini',face,360,56)
    await render(name,'-Dial',dial,36,36)
  }
}
main().catch(err=>{console.error(err);process.exitCode=1})
