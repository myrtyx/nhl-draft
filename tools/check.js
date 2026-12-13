// Контроли перед выкатом. Гонять всегда: node tools/check.js
const C = require('../core.js');
const fs = require('fs');
const P0 = () => C.prepare(JSON.parse(fs.readFileSync(__dirname + '/../data/yahoo_proj.json','utf8')));
let fail = 0;
const say = (ok, name, got) => { console.log((ok ? '  ок   ' : '  ПЛОХО') + '  ' + name + ': ' + got); if (!ok) fail++; };

let t = Date.now(); const P = P0(); const tp = Date.now() - t;
// предел — под мак; lynx (ночной снимок) раза в 4 медленнее, nightly.sh даёт свой
const LIM = +process.env.CHECK_PREPARE_MS || 1500;
say(tp < LIM, 'скорость prepare', tp + ' мс (предел ' + LIM + ')');

const teams = C.simulate(P, 0);
let bad = 0, st = 0, sum = 0;
for (const tm of teams){
  const u = {}; for (const s of ['C','LW','RW','D','G','BN']) u[s] = (tm.at[s]||[]).length;
  if (u.C>2||u.LW>2||u.RW>2||u.D>4||u.G>2||u.BN>4) bad++;
  st += u.C+u.LW+u.RW+u.D+u.G;
  const r = ['C','LW','RW','D','G','BN'].flatMap(s => tm.at[s]||[]);
  for (const c of C.SK_CATS) sum += C.pWin(c, C.catSum(r,c,false), false);
  for (const c of C.G_CATS)  sum += C.pWin(c, C.catSum(r,c,true), true);
}
say(bad === 0, 'составы легальны', bad ? bad + ' незаконных' : 'все 12');
say(st/teams.length === 12, 'стартеров', (st/teams.length).toFixed(1) + '/12');
const cal = sum/teams.length;
// pts = победа + ½ ничьей: у средней команды лиги против средней — около ½.
// Только около: в сезоне прогнозы Yahoo по вбрасываниям и хитам кучнее у
// немногих, и средняя команда чуть ниже средней лиги — 20 прогонов с шумом
// дают 0.479 на 17.10 и 0.456 на 26.10 при тех же цифрах у игроков, ночной
// снимок упал на ±0.05. Ловим поломку формулы: без ничьих (один p7) — ~0.37.
let pts = 0, mono = 0;
for (const tm of teams){
  const w = C.winProbs(['C','LW','RW','D','G','BN'].flatMap(s => tm.at[s]||[]));
  pts += w.pts; if (w.pts < w.p7 - 1e-9 || w.pts > 1) mono++;
}
pts /= teams.length;
say(Math.abs(cal - 6) < 0.25, 'калибровка', cal.toFixed(3) + ' (эталон 6.000)');

const ps = [0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5];
say(Math.abs(C.pAtLeast(ps, 7) - 0.3872) < 0.001, 'свёртка P(7 из 12)',
    C.pAtLeast(ps,7).toFixed(4) + ' при всех 50% (эталон 0.3872)');

say(Math.abs(pts - 0.5) < 0.1 && !mono, 'pts лиги', pts.toFixed(3) + ' в среднем (эталон 0.500)' + (mono ? ', pts < p7 у ' + mono : ''));

// Поправка драфта на возраст и клуб: до сезона работает один раз, в сезоне — никогда.
{
  const raw = fs.readFileSync(__dirname + '/../data/yahoo_proj.json','utf8');
  const mk = pre => { const d = JSON.parse(raw); if (pre) d.preseason = true; else delete d.preseason;
    d.skaters.forEach((p,i) => { p.age = i % 2 ? 35 : 21; p.moved = i % 4 === 1; }); return d; };
  const src = JSON.parse(raw).skaters, off = mk(false), on = mk(true);
  C.prepare(off); C.prepare(on); C.prepare(on);
  const near = (x,y) => Math.abs(x - y) < 1e-6;
  say(off.skaters.every((p,i) => p.g === src[i].g && p.sog === src[i].sog), 'возраст: в сезоне прогноз не тронут', 'ок');
  say(near(on.skaters[0].g, src[0].g*1.16) && near(on.skaters[1].g, src[1].g*0.90*0.83)
      && near(on.skaters[3].g, src[3].g*0.90) && on.skaters[1].hit === src[1].hit,
      'возраст: до сезона молодым +16 %, 35 и новый клуб −25 %', (on.skaters[1].g/src[1].g).toFixed(3));
}

process.exit(fail ? 1 : 0);
