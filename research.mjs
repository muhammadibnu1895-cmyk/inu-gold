import {smart} from './smart.mjs';
import {aggregate,technical} from './indicators.mjs';
export function multi(bars){return Object.fromEntries([5,15,60,240].map(n=>[n,technical(aggregate(bars,n))]));}
export function score(bars){const s=smart(bars);return {...s,score:s.signal==='WAIT'?0:100,scale:'rule confirmation, not probability'};}
export function smartBacktest(bars){const trades=[];let p=null;for(let i=50;i<bars.length;i++){const b=bars[i];if(!p){const s=smart(bars.slice(0,i));if(s.signal==='WAIT')continue;const risk=Math.abs(s.entry-s.sl),d=s.signal==='BUY'?1:-1;if(!(risk>0))continue;p={signal:s.signal,entry:b.open,sl:b.open-d*risk,tp:b.open+d*2*risk,risk};}const d=p.signal==='BUY'?1:-1;const stop=d===1?b.low<=p.sl:b.high>=p.sl,target=d===1?b.high>=p.tp:b.low<=p.tp;if(stop||target){const exit=stop?(d===1?Math.min(b.open,p.sl):Math.max(b.open,p.sl)):p.tp;trades.push({...p,result:d*(exit-p.entry)/p.risk});p=null;}}return trades;}
export function validateSnapshot(s,now=Date.now()){if(!s||s.demo!==true||!Number.isFinite(s.time)||now-s.time>60000||s.time>now+5000||!['BUY','SELL','WAIT'].includes(s.signal))throw Error('Invalid or stale demo snapshot');return s;}
