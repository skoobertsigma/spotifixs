// Companion artwork for cinema-tabs.cjs. The outer 44pt and 52pt stay fixed
// when Spotify folds the card. Keep the middle clear for text and controls.
module.exports = function miniPlayers({rand,rect,oval,dot,ring,shape,stroke,line,group,
  mirror,gradient,bg,glow,neon,star,specks,rim,rain,city,code,digit}) {
  const mini = {}
  function dial(top,bottom,edge,r=18) {
    bg(top,bottom)
    rim(r,edge,1.2,1,1)
  }
  function ticks(n,color,r=16,len=2,weight=.75) {
    for(let i=0;i<n;i++) group(`rotate(${360*i/n} 18 18)`,()=>{
      line(18,18-r,18,18-r+len*(i%3?.65:1),color,weight)
    })
  }
  function rivet(x,y,metal) {
    dot(x,y,1.9,'100a08')
    dot(x,y-.25,1.45,metal)
    line(x-.75,y+.5,x+.75,y-1,'311600',.55)
  }
  function rainGlass(count) {
    rain(count,'f8e6ff',-.28,.32)
    for(let i=0;i<count/6;i++){
      const x=rand()*360, y=rand()*56
      oval(x,y,1.1,1.5,'090819',.65)
      oval(x-.1,y+.48,.81,.5,'ffc4f4',.64)
    }
  }

  // Flying over the bridge, reflected advertising and a holographic iris.
  mini.NightCity = [
    () => {
      bg('260e32','411839','180d2e')
      glow(33,5,138,46,'ff2893',.9)
      glow(295,36,112,69,'015afb',.91)
      city(59,25,'120d28',['ff428c','228aff','ffe3ee'])
      for(let i=0;i<3;i++) {
        neon(`M${159+i*36} -2L${280+i*36} 55`,['d63bba','e62a6e','51afff'][i],1.2,.89)
        shape(`M${167+i*36} 0l110 52h14L${180+i*36} 0Z`,'ff8dfe',.16)
      }
      rainGlass(350)
      for(let y=0;y<55;y+=2) rect(0,y,360,.48,'ae5ba4',.18)
      neon('M22 3H147L155 6H249L257 3H338','ec41ce',.93)
      neon('M214 51H347','79caff',1.1)
    },
    () => {
      dial('a81278','35176f','ffd0f8')
      ring(18,18,14.2,'ff63cb',.85)
      for(let i=0;i<4;i++) group(`rotate(${i*90} 18 18)`,()=>stroke('M7 8Q12 2 20 3','ed9ae5',1.65))
      for(let y=0;y<36;y+=1.6) rect(0,y,36,.55,'b6a3fc',.25)
      glow(24,4,10,3,'ffcefd')
      glow(7,29,10,3,'6ceaff')
    }
  ]

  // Endurance: twelve modules, orbital paths and the edge of the planet.
  mini.Periapsis = [
    () => {
      bg('070910','1b1c23','080912')
      glow(214,33,116,42,'bd7b40',.51)
      dot(214,29,23,'070811')
      ring(214,29,23,'f0a558',1.5)
      for(let i=0;i<3;i++) group(`rotate(${-8-i*3} 215 28)`,()=>oval(215,28,176,5+i*3,'none',.64,'ffe0a0',.75))
      specks(298,'faf6e8',.58)
      shape('M-5 26Q139 40 320 57H-5Z',gradient(['6c7583','262333','020412']))
      glow(99,39,66,7,'9dddf0',.31)
      stroke('M-5 26Q139 40 320 57','ffe6c2',.9)
      for(let x=6;x<357;x+=6) rect(x,0,.65,x%30?2:5,'f6d4a5',.82)
      star(266,11,5,'fff7e3',1,4,.2)
    },
    () => {
      bg('0b0c10','2a2626')
      ring(18,18,15,'a89573',1.8)
      for(let i=0;i<12;i++) group(`rotate(${i*30} 18 18)`,()=>{
        rect(15,1,6,4,i===0?'fcaf4b':'ffedcd',1,.65)
        rect(16,1.4,4,1,'947c65')
      })
      dot(18,18,13.75,gradient(['fffae4','d1c0a4']))
    }
  ]

  // Cascading code outside a CRT terminal window.
  mini.DigitalRain = [
    () => {
      bg('010b04','021a0a','020b06')
      for(let x=2;x<360;x+=6){
        const y=rand()*68-3
        glow(x,y,6,21,'24fc71',.31)
        for(let j=0;j<10;j++) code(x,y-j*6,j?'28f685':'a5ffbc',j?rand()*.64:.94)
      }
      rect(52,6,137,43,'020c05',.7,1)
      stroke('M64 6H52V16M52 39V49H64M177 49H189V39M189 16V6H177','49ff7a',1)
      for(let j=0;j<8;j++) rect(210+10*j,3,rand()*8,1.6,'44ff77')
      for(let y=0;y<56;y+=2) rect(0,y,360,.78,'001505',.55)
      rim(3,'41ff8e',.72,.9,.8)
    },
    () => {
      dial('baffbd','29de66','004617',1)
      for(let j=0;j<36;j+=2) rect(0,j,36,.65,'095120',.22)
      mirror(()=>stroke('M9 3H3V10M3 26V33H9','063719',1.4))
    }
  ]

  // An ornithopter against the sun, radial ridges of a worm.
  mini.Arrakis = [
    () => {
      bg('562112','d36821','482115')
      glow(227,17,91,54,'ffb03d',.85)
      dot(227,17,15,'ffdd86')
      shape('M0 13Q64 34 160 19T360 22V56H0Z','8c3816')
      shape('M0 14Q64 0 160 29T360 21V56H0Z','57210c')
      shape('M0 34Q74 25 167 39T360 25V56H0Z','2a110b')
      for(let i=0;i<6;i++) stroke(`M0 ${34+i*3}Q74 ${25+i*3} 167 ${39+i*2.5}T360 ${25+i*3.4}`,'fcb964',.67,i?.5:1)
      group('translate(227 13) rotate(-9)',()=>{
        shape('M-21 2L-3 0L-15 -7L0 -1L17 -6L5 0L23 2L3 2L1 6L-3 2Z','241308')
      })
      specks(134,'ffe79c',.34)
    },
    () => {
      dial('ffe4a9','ffa443','873007')
      ticks(48,'873007',16.6,2.6,1)
      ring(18,18,14,'bc5c13',.75)
    }
  ]

  // DeLorean dash. Cable runs and three arms of the flux capacitor.
  mini.TimeSignal = [
    () => {
      bg('3c392d','141713','1b1b13','433829')
      rect(3,3,354,50,'090c0a',1,4)
      rect(51,5,133,44,'14211b',1,3)
      for(let x=55;x<182;x+=3.5) rect(x,6,1.55,42,'000905',.63)
      for(const [j,c] of ['ff3928','49fc86','ffb528'].entries()){
        const y=7+j*5
        stroke(`M190 ${y}h12l8 7h23l14 14h38l10 -11h50`,c,2.2,.92)
        rect(55+j*43,2,39,2,c)
        glow(74+j*43,3,28,4,c,.45)
      }
      for(const x of [5,355]) for(const y of [6,49]) rivet(x,y,'948d73')
      rect(205,6,48,44,'131a19',1,5)
      for(let i=0;i<3;i++) group(`rotate(${120*i} 229 27)`,()=>{
        rect(226,27,6,18,'783503',1,2)
        stroke('M229 28V42','72faff',2.1)
        rect(225,40,8,4,'ef4718',.94,1)
      })
      dot(229,27,3,'ffffc0')
      for(let x=275;x<346;x+=7) rect(x,4,4,3,x<316?'ffbc12':'eb3010')
    },
    () => {
      dial('15321f','04170c','48fe8c',5)
      for(let i=0;i<6;i++) rect(7+i*4,3,2.8,1.65,i===5?'ff722a':'60ff73')
      mirror(()=>stroke('M4 7V29M10 32H5','4cba70',.91))
    }
  ]

  // The city folds upwards on both sides of the dream. Brass safe dial.
  mini.Totem = [
    () => {
      bg('355054','111d25','3e3530')
      for(let i=0;i<2;i++) group(i?'translate(360 56) rotate(180)':'translate(0 0)',()=>{
        for(let x=0;x<360;x+=14) {
          const d=6+Math.pow(Math.sin(x/66),2)*rand()*16
          rect(x,0,13,d,'091618')
          for(let y=1;y<d-1;y+=3) for(let j=0;j<4;j++)
            rect(x+1+3*j,y,1.6,1.3,rand()<.31?'f6bf7c':'687270',.6)
        }
      })
      mirror(()=>{
        for(let j=0;j<4;j++) stroke(`M${98+j*20} 0L${128+j*16} 28L${100+j*19} 56`,'efb169',.77,.8-j*.1)
      })
      glow(180,26,28,48,'e8cb9e',.36)
      rim(10,'ebb779',.76,.7)
    },
    () => {
      bg('1b292b','071419')
      ring(18,18,16,gradient(['ffe1b3','73442e','f5bb75']),3)
      ticks(36,'fff5df',16.5,2.2)
      ring(18,18,14,'c68c57',.6)
      shape('M16 2h4l-2 4Z','240f08')
    }
  ]

  // Blinds in a late-night café. Pink neon against a turquoise clock face.
  mini.AfterHours = [
    () => {
      bg('021416','263b3a','250d15')
      glow(200,24,99,42,'db2243',.78)
      glow(340,10,53,48,'0af4e0',.5)
      for(let y=3;y<56;y+=5) rect(0,y,360,2.8,'030d15',.67)
      group('rotate(-12 226 27)',()=>{
          dot(226,27,19,'070f17',.88)
          ring(226,27,18.3,'ff4163',1.7)
          for(let i=0;i<12;i++) group(`rotate(${30*i} 226 27)`,()=>rect(225.3,11,1.4,i%3?1.8:3.4,'ffe3aa'))
          neon('M226 15V27L234 20','57fae7',1.5)
          dot(226,27,2,'fff9e0')
        })
        mirror(()=>{for(let i=0;i<3;i++) line(62+i*6,14,55+i*6,39,'fa2658',1.3,.66)})
      rainGlass(220)
      neon('M5 31V17Q5 4 17 4H290','42fcec',1.32)
      neon('M356 28V39Q356 51 344 51H194','ff2142',1.2)
    },
    () => {
      dial('0e3b37','061419','4ffff0')
      ticks(12,'64faff',15.5,3.3,1.12)
      ring(18,18,11.7,'007f88',.87)
      neon('M18 1V5','ff3446',1.4)
    }
  ]

  // Reflections off a helmet visor, passing street lights, speedometer.
  mini.LastRide = [
    () => {
      bg('091d13','215a36','021514')
      for(let x=0;x<360;x+=23){
        const y=3+rand()*14
        glow(x,y,23,5,'58ff9a',.52)
        line(x-10,y+3,x+7,y-1,'d1ff9f',1.2,.84)
      }
      for(let i=0;i<16;i++) {
        const x=rand()*350
        stroke(`M${x} ${15+rand()*24}l63 -14`,'73ffa8',rand()*1.2,.35)
      }
      for(let j=0;j<2;j++) neon(`M-4 ${52+j*4}Q249 49 362 ${8+j*9}`,'ff3c12',1.3)
      shape('M0 54Q130 22 360 42V58H0Z','010e0e',.58)
      stroke('M15 13Q27 1 149 3','c6ffc9',.87)
    },
    () => {
      dial('07392b','040d0a','70e7aa')
      ticks(28,'d1ffc8',16.2,2.2)
      neon('M23 3Q32 7 33 16','ff4c21',2.2)
      stroke('M4 22Q2 14 8 8','80ff98',1.9)
    }
  ]

  // A police helicopter sweeps a blue Los Angeles night.
  mini.NightWatch = [
    () => {
      bg('020b1b','164484','081431')
      glow(212,38,110,58,'4c89e5',.63)
      shape('M207 14L266 55H319L214 14Z',gradient(['c4f8ff','c4f8ff/0']),.88)
      shape('M208 15L180 9L182 14L202 18Q218 22 220 17Q216 10 208 11Z','041020')
      stroke('M193 8L225 11M209 9V13M203 21H217','060b12',1.25)
      dot(183,10,1.15,'ff381b')
      dot(217,17,1.8,'def9ff')
      city(56,19,'081225',['ffb578','79cfff','e9ffff'])
      for(let x=0;x<360;x+=5) glow(x,47+rand()*6,3.5,2.7,rand()<.7?'88ceff':'f8b080',rand())
      stroke('M4 9L9 4H75M285 4H351L356 9','9fdcff',1)
    },
    () => {
      dial('1d3958','031327','8edaff')
      ring(18,18,14.5,'6392bc',.75)
      mirror(()=>stroke('M2 18h5M18 2v5M18 29v5','bcecff',1.3))
      glow(18,3,9,3,'e0fcff',.89)
    }
  ]

  // Chrome radio, two-tone Cadillac fins and the bulbs above the diner floor.
  mini.TwistContest = [
    () => {
      bg('340e23','84253d','370c1b')
      const metal=gradient(['7b6b65','fff8dd','756869','fee1a8'])
      for(let j=0;j<6;j++) rect(11,12+j*5.8,338,2.85,'260b18',.56,1)
      rect(48,8,141,39,'340c16',.69,6)
      for(let x=18;x<350;x+=9) {
        glow(x,4,5,4,'ffbb34')
        dot(x,4,1.38,'ffffbd')
      }
      mirror(()=>{
        shape('M0 48L45 36L105 44L39 43L0 55Z',metal)
        shape('M-2 31L33 39L-2 45Z','ed3346')
      })
      for(let x of [203,226,249]) {
        star(x,26,x===226?11:6,'ffe291',1,4,.32)
        glow(x,26,16,16,'ff953c',.32)
      }
      neon('M5 35V20Q5 9 18 9H342Q355 9 355 20V36','fc4c67',1)
      stroke('M15 51H345','f7c28f',1.25)
    },
    () => {
      dial('fff9cd','ffc35f','ffe8a9')
      ring(18,18,14.3,'ba1637',1.4)
      for(let i=0;i<4;i++) group(`rotate(${90*i} 18 18)`,()=>star(18,3.9,2.8,'b30c2f'))
    }
  ]

  // Gotham's rain-soaked suspension bridge and the vanes of a searchlight.
  mini.TheSignal = [
    () => {
      bg('210608','a81d09','fd4b0a')
      glow(216,10,86,42,'ff8b49',.84)
      dot(217,17,14,'ffe389',.81)
      city(54,31,'21080a',['ff472a','fd844c'])
      for(let x of [49,185,321]) {
        rect(x-2,4,4,52,'100606')
        rect(x-5,7,10,2,'180806')
        stroke(`M${x-136} 5q68 68 136 0`,'120607',1.7)
        for(let j=0;j<136;j+=7) line(x-j,6+j*(1-j/136),x-j,44,'190909',.82)
        dot(x,4,1.3,'ff301d')
      }
      rect(0,42,360,5,'0d0607')
      rainGlass(460)
      neon('M0 2H360','f34317',.86)
    },
    () => {
      dial('6d1e0f','210a06','f0592b')
      for(let j=0;j<8;j++) group(`rotate(${45*j} 18 18)`,()=>shape('M11 3L23 2L20 4L12 5Z','ff853e',.82))
    }
  ]

  // A trumpet drawn as a single sweep of brass over hard cuts of color.
  mini.BlueSession = [
    () => {
      bg('190d23')
      for(const [x,a,c] of [[0,84,'b92625'],[85,108,'163451'],[196,22,'a62923'],[219,65,'3d2666'],[286,96,'ac4e14']]){
        shape(`M${x} 0h${a}l-19 56h${-a}Z`,c)
        rect(x,0,a,4,'ffbd53',.65)
      }
      shape('M221 29Q246 26 252 9V47Q246 34 221 34Z','ffab38')
      stroke('M179 30H226M198 30Q183 30 183 37T198 44H216Q230 44 222 33','ffaf48',2.75)
      for(let x=197;x<=213;x+=7) stroke(`M${x} 20V38M${x-2} 19h4`,'ffb347',2)
      for(let j=0;j<3;j++) line(257,26+j*3,284,12+j*17,'ffbc64',1.25)
      for(let x=1;x<350;x+=8) rect(x,50,5,1.4,'ffb652')
    },
    () => {
      bg('140b1b')
      for(let r=12;r<18;r+=1.65) ring(18,18,r,'cb5034',.74)
      dot(18,18,13.9,gradient(['ffdb66','ff8940']))
      stroke('M5 11L12 5M4 13L13 4','fa9d62',1.6)
    }
  ]

  // Entry plug hatch with interlocking armor and staggered caution stripes.
  mini.Blackout = [
    () => {
      bg('1c112a','341350','110d18')
      for(let x=0;x<360;x+=72) {
        shape(`M${x} 7h53l14 14v23h-56l-11-12Z`,'0a0810',.6)
        stroke(`M${x} 7h53l14 14v23`,'b960e1',.77,.83)
      }
      for(let j=0;j<3;j++) stroke(`M${191+j*16} 8l11 18-11 18`,'d1f94a',5)
      for(let x=0;x<360;x+=11) shape(`M${x} 0h6l-4 5h-6Z`,x>190?'ff802d':'c1f561')
      mirror(()=>{
        shape('M0 4L8 14V37L29 54H13L0 41Z','a8fb27')
        for(let i=0;i<4;i++) rect(46+i*7,49,5,2.6,'ff673c')
      })
    },
    () => {
      dial('481d57','1b0927','ff8229',5)
      mirror(()=>shape('M3 3H15L10 6H6V19L3 23ZM3 29L7 25V30H11L15 33H3Z','bdf441'))
      rect(14,29,8,2,'ff7824')
    }
  ]

  // A scarf streams past an open cockpit. The moon becomes a propeller hub.
  mini.OctoberFlight = [
    () => {
      bg('0d1d4d','413260','c35633')
      specks(154,'ffedbf',.75,36)
      for(let x=20;x<360;x+=39) star(x,5+rand()*9,2+rand()*2,'ffe6ad',.9,4,.18)
      for(let x=0;x<370;x+=16) oval(x,53,19,rand()*12+4,'191434')
      shape('M0 44C77 31 147 59 194 38Q210 29 224 34L209 39L225 42Q212 37 196 42C129 65 96 42 0 55Z','fa3a22')
      stroke('M143 26C179 0 186 40 214 24S247 19 266 29','ffd6a4',1.4,.95,'3 4')
      for(let x of [221,245,261]) {
        oval(x,29,16,5,'ffc671',.82)
        dot(x,25,7,'ffd294',.77)
      }
    },
    () => {
      dial('fff3a0','ffa542','ffebac')
      for(let j=0;j<4;j++) group(`rotate(${90*j+30} 18 18)`,()=>oval(18,4,6,1.7,'cc521c',.96))
      ring(18,18,11.7,'ffde72',1.14)
    }
  ]

  // Inside the railway carriage. Brass poles, hanging straps, punched ticket.
  mini.SixthStation = [
    () => {
      bg('3d160e','782f18','37130e')
      for(let x of [7,146,229,312]) {
          const pane = x===7 ? 128 : 73
        rect(x,7,pane+4,36,'23150e',1,4)
        rect(x+2,9,pane,32,gradient(['2c5b65','ab9b77','24596b']),1,3)
        line(x+2,30,x+pane+1,30,'112c33',.91)
        for(let j=0;j<27;j++){
          const a=x+3+rand()*(pane-7),b=30+rand()*10
          line(a,b,a+rand()*6,b,'c1e9de',.58,.59)
        }
        rect(x+pane+8,3,2.4,47,'daa565')
        rect(x+pane+6,5,6,4,'9f6632')
      }
      rect(0,3,360,2,'f6c783')
      for(let x of [24,137,179,214,260,298,337]) {
        rect(x,2,2,8,'e8cbae')
        ring(x+1,14,4.5,'fff1c5',1.45)
      }
      rect(29,6,160,38,gradient(['191215/0','191215/.76/.18','191215/.78/.66','191215/0'],'x'))
      rect(0,44,360,12,'4c1814')
      rect(0,46,360,1,'d79749')
      for(let x=4;x<360;x+=10) rect(x,47,1,6,'2a1209')
    },
    () => {
      dial('fff6d8','e9d5a7','bd713c',8)
      mirror(()=>{
        rect(1,4,2.6,28,'ba4934',.9)
        for(let y=3;y<34;y+=4) dot(5,y,.75,'965923')
        dot(1,18,2.4,'19323c')
      })
      stroke('M11 4H25M11 32H25','92562b',.9)
    }
  ]

  // Jellyfish Fields from under the surface. A flower-shaped porthole rim.
  mini.JellyfishJam = [
    () => {
      bg('169da2','035781','012653')
      for(let x=-25;x<380;x+=42) shape(`M${x} 0h18l-52 56h-38Z`,'60ffff',.13)
      for(let i=0;i<65;i++) {
        const x=rand()*360,y=rand()*56,r=rand()*4+.4
        ring(x,y,r,'8ef7ff',.65,.74)
        dot(x-r*.4,y-r*.4,r*.25,'ffffff')
      }
      for(const [x,y,r] of [[60,4,.65],[208,17,1],[236,32,.82],[341,8,.71]]) {
        group(`translate(${x} ${y}) rotate(12) scale(${r})`,()=>{
          for(let j=0;j<5;j++) group(`rotate(${72*j})`,()=>oval(0,-9,4,7,'none',.95,'ffd15b',1.8))
          ring(0,0,2.7,'ffc636',1.8)
        })
      }
      for(let x=0;x<360;x+=7) oval(x,55,6,4+rand()*7,'08214c',.9)
      stroke('M0 3q24 -4 48 0t48 0t48 0t48 0t48 0t48 0t48 0t48 0','a0f6e5',1.4)
    },
    () => {
      dial('fff789','ffbf10','fff49a')
      for(let j=0;j<10;j++) group(`rotate(${j*36} 18 18)`,()=>{
        dot(18,4,1.9,'fff5a6')
        dot(18,3.6,1.77,j%2?'a2b719':'c8860e')
      })
    }
  ]

  // The black moon rising into a red sky. The dial carries a pair of wings.
  mini.WingsOfLight = [
    () => {
      bg('210f35','65234c','dc353e')
      specks(244,'ffd1e6',.57,45)
      glow(218,24,80,43,'fb8778')
      for(let side of [-1,1]) group(`translate(220 43) scale(${side} 1)`,()=>{
        for(let j=0;j<7;j++){
          const x=101-j*6.8, y=-51+j*8
          shape(`M4 0Q${x*.72} ${y*.56+10} ${x} ${y}Q${x*.57} ${y*.44-2} 4 0Z`,'ffd4ff',.79-j*.07)
          stroke(`M6 0Q${x*.61} ${y*.49+5} ${x} ${y}`,'4a0c35',.91,.8)
        }
      })
      dot(220,23,18,'251132')
      ring(220,23,18.3,'fff0ff',.95)
      neon('M220 5V45M210 16H230','efbfff',1.06)
      for(let j=0;j<12;j++) rect(rand()*295,45+rand()*10,27+rand()*47,.64,'ff9992',.88)
    },
    () => {
      dial('563c72','2c1745','efbeff')
      mirror(()=>{
        for(let j=0;j<4;j++) shape(`M9 ${19+j*2}L${5+j} ${8+j*5}Q2 ${17+j*3} 9 ${21+j*2}Z`,'efcafb')
        star(12,5,2.6,'fff6fb',1,4)
      })
    }
  ]

  // A gilt frame and a letter being consumed by a trail of sparks.
  mini.Wildfire = [
    () => {
      bg('210e12','441714','170908')
      for(let i=0;i<75;i++) line(rand()*300,rand()*50,rand()*330,rand()*46,'e59356',.27,.12)
      glow(232,33,69,48,'f5420c',.91)
      group('translate(223 25) rotate(-16)',()=>{
        rect(-29,-14,58,30,'e7b073',.78,1)
        stroke('M-29 -14L0 6L29 -14M-29 16L-6 2M29 16L6 2','70502a',.97)
        dot(0,5,5,'96160b')
        ring(0,5,4,'ff9329',.88)
      })
      for(let x=205;x<280;x+=4) {
        const y=rand()*23+5
        shape(`M${x} 56q-9 -8 4 ${-y}q-5 8 8 ${y}Z`,'ff560f',.8)
      }
      for(let j=0;j<66;j++) dot(166+rand()*138,rand()*55,rand()*1.15,'ffcf70')
      rim(24,'ecae62',.88,.86,2)
      rim(24,'ecae62',.53,.78,4)
      mirror(()=>stroke('M19 5Q10 5 8 14T14 17Q16 13 12 13','f2bf78',1.12))
    },
    () => {
      dial('572216','290f0a','ffd287')
      ring(18,18,14.2,'c78236',.67)
      for(let j=0;j<8;j++) group(`rotate(${j*45} 18 18)`,()=>oval(18,3.4,2.8,1.12,'ffbf59'))
    }
  ]

  // Overlook lifts. The two semicircular position indicators sit over the doors.
  mini.LastFloor = [
    () => {
      bg('441408','170905','3c1408')
      for(let x=0;x<360;x+=7) rect(x,0,1.8,56,'99380d',.46)
      for(const x of [102,216]) {
        rect(x-44,8,88,48,'180609')
        for(let i=-1;i<=0;i++) {
          rect(x+i*38+1,10,36,46,gradient(['670805','ab130d','580904'],'x'))
          rect(x+i*38+2,11,1,45,'db6039')
        }
        rect(x-44,8,88,2,'edae5c')
        shape(`M${x-14} 9a14 9 0 0 1 28 0Z`,'eaaa57')
        for(let i=-4;i<5;i++) line(x+i*2,7,x+i*2.25,4+Math.abs(i)*.36,'4b2513',.65)
        line(x,9,x+(x===102?-6:6),2.8,'9e1707',1.55)
      }
      for(let x of [54,159,264]) {
        rect(x-3,6,6,45,'be7437')
        rect(x-2,8,4,41,'3f0f09')
        for(let y of [14,25,36]) dot(x,y,1.65,'e9a255')
      }
      rect(26,10,170,39,gradient(['270909/0','240709/.68/.22','240709/.68/.69','270909/0'],'x'))
      rect(0,49,360,7,'2c0b07')
      line(0,49,360,49,'d7873c',1.1)
    },
    () => {
      bg('ffe29d','e58d46','ffc977','ea8a40')
      for(let i=0;i<34;i++) rect(rand()*36,rand()*36,12,.25,'86431e',.36)
      rim(8,'60280a',.9,1,2.8)
      for(let x of [6,30]) for(let y of [6,30]) rivet(x,y,'ffc068')
    }
  ]

  // Meter bridge over the drum kit. The metronome and a tensioned snare.
  mini.Caravan = [
    () => {
      bg('140e08','392411','110b07')
      for(let x=9;x<352;x+=6){
        const d=2+rand()*6
        for(let j=0;j<d;j++) rect(x,46-j*4,4,2.5,j>=6?'ff5024':'f7ad39',x<180?.19:.65)
      }
      rect(185,5,72,43,'090708',1,3)
      rect(188,8,66,37,gradient(['ffcf84','a35a16']),1,2)
      for(let j=0;j<25;j++) group(`rotate(${(j-12)*3.9} 221 45)`,()=>rect(220.5,13,1,j%3?3:6,j>19?'d8210c':'281208'))
      stroke('M221 44L241 17','250e06',1.6)
      dot(221,44,5,'1b0b08')
      for(let x=8;x<356;x+=8) rect(x,3,3.6,1.45,'fed592')
      mirror(()=>{for(let y of [8,47]) rivet(6,y,'f5c16a')})
    },
    () => {
      dial('432812','150e0a','ffc360')
      ring(18,18,14.55,'ad6b27',1.04)
      for(let i=0;i<8;i++) group(`rotate(${i*45} 18 18)`,()=>rect(16.6,1,2.8,3.6,'ffe3a5',1,.8))
    }
  ]
  return mini
}
