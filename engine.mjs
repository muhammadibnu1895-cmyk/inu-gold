export function analyze(bars){
if(bars.length<30)return {signal:'WAIT',reason:'Insufficient data'};
const b=bars.at(-1),p=bars.slice(-21,-1),avg=p.reduce((s,x)=>s+x.close,0)/p.length;
const hi=Math.max(...p.map(x=>x.high)),lo=Math.min(...p.map(x=>x.low));
const atr=p.reduce((s,x)=>s+x.high-x.low,0)/p.length;
if(!Number.isFinite(atr)||atr<=0)return {signal:'WAIT'};
const signal=b.close>hi&&b.close>avg?'BUY':b.close<lo&&b.close<avg?'SELL':'WAIT';
const d=signal==='BUY'?1:-1;
return signal==='WAIT'?{signal,reason:'No confirmed breakout'}:{signal,entry:b.close,sl:b.close-d*atr,tp:b.close+d*2*atr,reason:'Closed candle breakout'};
}
export function backtest(bars){let trades=[],position=null;for(let i=30;i<bars.length;i++){const b=bars[i];if(position){const buy=position.signal==='BUY',stop=buy?b.low<=position.sl:b.high>=position.sl,target=buy?b.high>=position.tp:b.low<=position.tp;if(stop||target){trades.push({...position,result:stop?-1:2});position=null;}continue;}const s=analyze(bars.slice(0,i));if(s.signal!=='WAIT'){const risk=Math.abs(s.entry-s.sl),d=s.signal==='BUY'?1:-1;position={...s,entry:b.open,sl:b.open-d*risk,tp:b.open+d*2*risk};}}return trades;}
export function parseCSV(text){const rows=text.trim().split(/\r?\n/);const sep=rows[0].includes('\t')?'\t':',';const h=rows.shift().split(sep).map(x=>x.toLowerCase().replace(/[<>"]/g,'').trim());const keys=['open','high','low','close'];if(keys.some(k=>!h.includes(k)))throw Error('OHLC headers required');return rows.map(row=>{const a=row.split(sep),b=Object.fromEntries(keys.map(k=>[k,Number(a[h.indexOf(k)])]));if(keys.some(k=>!a[h.indexOf(k)]?.trim()||!Number.isFinite(b[k])||b[k]<=0)||b.high<Math.max(b.open,b.close,b.low)||b.low>Math.min(b.open,b.close))throw Error('Invalid OHLC');return b;});}
