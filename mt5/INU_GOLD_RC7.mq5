#property strict
#property version "3.07"
#include <Trade/Trade.mqh>
CTrade trade;
enum TradeDirection { BOTH=0, BUY_ONLY=1, SELL_ONLY=2 };
input TradeDirection Direction=BOTH;
// Trailing disabled: cash exit mode only
input double NetProfitTargetUSD=2.0;
input double MaxLossUSD=10.0;
input double ExitCostReserveUSD=0.50;
input int MaxDeviationPoints=10;
input double BandDeviation=2;
input int SessionStart=0;
input int SessionEnd=24;
input double ATRMultiplier=1.5;

input double RangeADX=18;
input bool AuditDeals=true;
input bool EnableDemoTrading=false;
input bool EmergencyStop=false;
input bool NewsBlocked=true; // manual news lock, fail closed
input double RiskPercent=0.25;
input double DailyLossPercent=1.0;
input int MaxSpreadPoints=40;
input int StopPoints=300;
input int TrailPoints=300;
input ulong Magic=260127;
input int CooldownBars=5;
input double RetestATR=0.25;
input double MinADX=20;
input double CostReservePercent=15;
input int MaxTradesPerDay=4;
int fast,slow,rsi,h1,h4,atr,adx,bands;
datetime last=0;
int OnInit(){
 if(AccountInfoInteger(ACCOUNT_TRADE_MODE)!=ACCOUNT_TRADE_MODE_DEMO)return INIT_FAILED;
 if(AccountInfoString(ACCOUNT_CURRENCY)!="USD"||NetProfitTargetUSD<=0||MaxLossUSD<=0||ExitCostReserveUSD<0||ExitCostReserveUSD>=MaxLossUSD)return INIT_PARAMETERS_INCORRECT;
 if(MaxDeviationPoints<0||BandDeviation<=0)return INIT_PARAMETERS_INCORRECT;
 if(SessionStart<0||SessionEnd>24||SessionStart>=SessionEnd||ATRMultiplier<=0||RangeADX<0||RangeADX>100)return INIT_PARAMETERS_INCORRECT;
 if(CooldownBars<1||MaxTradesPerDay<1||RetestATR<=0||RetestATR>1||MinADX<0||MinADX>100||CostReservePercent<0||CostReservePercent>=100)return INIT_PARAMETERS_INCORRECT;
 if(RiskPercent<=0||RiskPercent>1||DailyLossPercent<=0||DailyLossPercent>3||StopPoints<=0||TrailPoints<=0||MaxSpreadPoints<=0)return INIT_PARAMETERS_INCORRECT;
 fast=iMA(_Symbol,PERIOD_M1,20,0,MODE_EMA,PRICE_CLOSE);slow=iMA(_Symbol,PERIOD_M15,50,0,MODE_EMA,PRICE_CLOSE);rsi=iRSI(_Symbol,PERIOD_M15,14,PRICE_CLOSE);
 h1=iMA(_Symbol,PERIOD_H1,50,0,MODE_EMA,PRICE_CLOSE);h4=iMA(_Symbol,PERIOD_H4,50,0,MODE_EMA,PRICE_CLOSE);atr=iATR(_Symbol,PERIOD_M15,14);
 adx=iADX(_Symbol,PERIOD_M15,14);
 bands=iBands(_Symbol,PERIOD_M15,20,0,BandDeviation,PRICE_CLOSE);
 Print("INU GOLD RC7 initialized");
 trade.SetExpertMagicNumber(Magic);trade.SetDeviationInPoints(MaxDeviationPoints);trade.SetTypeFillingBySymbol(_Symbol);
 return fast==INVALID_HANDLE||slow==INVALID_HANDLE||rsi==INVALID_HANDLE||h1==INVALID_HANDLE||h4==INVALID_HANDLE||atr==INVALID_HANDLE||adx==INVALID_HANDLE||bands==INVALID_HANDLE?INIT_FAILED:INIT_SUCCEEDED;
}
void OnDeinit(const int reason){IndicatorRelease(fast);IndicatorRelease(slow);IndicatorRelease(rsi);IndicatorRelease(h1);IndicatorRelease(h4);IndicatorRelease(atr);IndicatorRelease(adx);IndicatorRelease(bands);}
bool DailyGuard(){
 MqlDateTime d;TimeToStruct(TimeCurrent(),d);d.hour=0;d.min=0;d.sec=0;
 if(!HistorySelect(StructToTime(d),TimeCurrent()))return false;
 double pnl=0;for(int i=0;i<HistoryDealsTotal();i++){ulong t=HistoryDealGetTicket(i);pnl+=HistoryDealGetDouble(t,DEAL_PROFIT)+HistoryDealGetDouble(t,DEAL_SWAP)+HistoryDealGetDouble(t,DEAL_COMMISSION)+HistoryDealGetDouble(t,DEAL_FEE);}
 double bal=AccountInfoDouble(ACCOUNT_BALANCE),eq=AccountInfoDouble(ACCOUNT_EQUITY);
 return MathMin(pnl,pnl+eq-bal)>-MathMax(0,bal-pnl)*DailyLossPercent/100;
}
bool EntryGuard(){
 MqlDateTime d;TimeToStruct(TimeCurrent(),d);d.hour=0;d.min=0;d.sec=0;
 if(!HistorySelect(StructToTime(d)-86400,TimeCurrent()))return false;
 datetime day=StructToTime(d),latest=0;int count=0;
 for(int i=0;i<HistoryDealsTotal();i++){ulong t=HistoryDealGetTicket(i);
 if(HistoryDealGetInteger(t,DEAL_MAGIC)!=(long)Magic||HistoryDealGetString(t,DEAL_SYMBOL)!=_Symbol)continue;
 datetime when=(datetime)HistoryDealGetInteger(t,DEAL_TIME);
 if(when>latest)latest=when;
 if(when>=day&&HistoryDealGetInteger(t,DEAL_ENTRY)==DEAL_ENTRY_IN)count++;
 }return count<MaxTradesPerDay&&TimeCurrent()-latest>=CooldownBars*60;
}
void OnTick(){
 if(AccountInfoInteger(ACCOUNT_TRADE_MODE)!=ACCOUNT_TRADE_MODE_DEMO||!TerminalInfoInteger(TERMINAL_CONNECTED)||!EnableDemoTrading||EmergencyStop)return;
 MqlTick q;if(!SymbolInfoTick(_Symbol,q)||q.ask<=q.bid||TimeCurrent()-q.time>30)return;
 bool occupied=false;
 for(int i=PositionsTotal()-1;i>=0;i--){
 ulong ticket=PositionGetTicket(i);
 if(ticket==0||PositionGetString(POSITION_SYMBOL)!=_Symbol)continue;
 occupied=true;
 if(PositionGetInteger(POSITION_MAGIC)!=(long)Magic)continue;
 ulong id=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
 double net=PositionGetDouble(POSITION_PROFIT)+PositionGetDouble(POSITION_SWAP)-ExitCostReserveUSD;
 if(!HistorySelectByPosition(id)){Print("RC7 history unavailable; broker SL retained");continue;}
 for(int j=0;j<HistoryDealsTotal();j++){
 ulong deal=HistoryDealGetTicket(j);
 net+=HistoryDealGetDouble(deal,DEAL_COMMISSION)+HistoryDealGetDouble(deal,DEAL_FEE)+HistoryDealGetDouble(deal,DEAL_PROFIT)+HistoryDealGetDouble(deal,DEAL_SWAP);
 }
 if(net>=NetProfitTargetUSD||net<=-MaxLossUSD){
 bool ok=trade.PositionClose(ticket,MaxDeviationPoints);
 Print("RC7 close estimated net=",net," accepted=",ok," retcode=",trade.ResultRetcode()," fill=",trade.ResultPrice());
 }
 }
 if(occupied)return;
 if(NewsBlocked||!EntryGuard()||!DailyGuard()||!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)||!MQLInfoInteger(MQL_TRADE_ALLOWED)||(q.ask-q.bid)/_Point>MaxSpreadPoints)return;
 MqlDateTime session;TimeToStruct(TimeCurrent(),session);if(session.hour<SessionStart||session.hour>=SessionEnd)return;
 datetime bar=iTime(_Symbol,PERIOD_M15,0);if(bar==0||bar==last)return;
 MqlRates day[1], candle[1]; double v[1];
 if(CopyRates(_Symbol,PERIOD_D1,1,1,day)!=1||CopyRates(_Symbol,PERIOD_M1,1,1,candle)!=1||CopyBuffer(atr,0,1,1,v)!=1||v[0]<=0)return;
 if(day[0].high<=day[0].low||candle[0].time<iTime(_Symbol,PERIOD_D1,0))return;
 last=bar;
 bool buySweep=candle[0].low<day[0].low&&candle[0].close>day[0].low&&candle[0].close>candle[0].open;
 bool sellSweep=candle[0].high>day[0].high&&candle[0].close<day[0].high&&candle[0].close<candle[0].open;
 int score=buySweep==sellSweep?0:buySweep?100:-100;
 Print("RC7 H-1 ",TimeToString(day[0].time,TIME_DATE)," O=",day[0].open," H=",day[0].high," L=",day[0].low," C=",day[0].close," signal=",score);
 Print("INU GOLD RC7 demo score: ",score);if(score==0||(Direction==BUY_ONLY&&score<0)||(Direction==SELL_ONLY&&score>0))return;
 bool buy=score>0;double entry=buy?q.ask:q.bid;
 double dist=MathMax(StopPoints,SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL)+MaxSpreadPoints+2)*_Point;
 dist=MathMax(dist,ATRMultiplier*v[0]);
 double sl=NormalizeDouble(entry+(buy?-dist:dist),_Digits),tp=0;
 // cash target managed on ticks; broker SL remains
 double worstEntry=entry+(buy?1:-1)*MaxDeviationPoints*_Point;
 double loss;if(!OrderCalcProfit(buy?ORDER_TYPE_BUY:ORDER_TYPE_SELL,_Symbol,1,worstEntry,sl,loss)||loss>=0)return;
 double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);if(step<=0)return;
 double budget=MathMin(MaxLossUSD-ExitCostReserveUSD,AccountInfoDouble(ACCOUNT_EQUITY)*RiskPercent/100)*(1-CostReservePercent/100);
 double volume=MathFloor(budget/(-loss)/step)*step;
 volume=NormalizeDouble(MathFloor(MathMin(volume,SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX))/step+1e-9)*step,8);
 if(volume<SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN)){Print("RC7 skip: minimum lot exceeds budget");return;}
 double check,margin;ENUM_ORDER_TYPE side=buy?ORDER_TYPE_BUY:ORDER_TYPE_SELL;
 if(!OrderCalcProfit(side,_Symbol,volume,worstEntry,sl,check)||check>=0||-check>budget+0.000001){Print("RC7 skip: risk validation");return;}
 if(!OrderCalcMargin(side,_Symbol,volume,entry,margin)||margin>AccountInfoDouble(ACCOUNT_MARGIN_FREE)){Print("RC7 skip: margin");return;}
 Print("RC7 planned loss ",-check," budget ",budget," volume ",volume," quote ",entry," worst entry ",worstEntry," sl ",sl," tp ",tp);
 bool sent=buy?trade.Buy(volume,_Symbol,0,sl,tp):trade.Sell(volume,_Symbol,0,sl,tp);Print("INU demo order ",sent," retcode ",trade.ResultRetcode()," fill ",trade.ResultPrice()," order ",trade.ResultOrder()," deal ",trade.ResultDeal());
}

void OnTradeTransaction(const MqlTradeTransaction &trans,const MqlTradeRequest &request,const MqlTradeResult &result){
 if(!AuditDeals||trans.type!=TRADE_TRANSACTION_DEAL_ADD||!HistoryDealSelect(trans.deal))return;
 if(HistoryDealGetInteger(trans.deal,DEAL_MAGIC)!=(long)Magic||HistoryDealGetString(trans.deal,DEAL_SYMBOL)!=_Symbol)return;
 Print("RC7 AUDIT deal=",trans.deal," position=",HistoryDealGetInteger(trans.deal,DEAL_POSITION_ID)," reason=",HistoryDealGetInteger(trans.deal,DEAL_REASON)," price=",HistoryDealGetDouble(trans.deal,DEAL_PRICE)," pnl=",HistoryDealGetDouble(trans.deal,DEAL_PROFIT)+HistoryDealGetDouble(trans.deal,DEAL_COMMISSION)+HistoryDealGetDouble(trans.deal,DEAL_SWAP)+HistoryDealGetDouble(trans.deal,DEAL_FEE));
}
double OnTester(){
 double n=TesterStatistics(STAT_TRADES),p=TesterStatistics(STAT_PROFIT),dd=TesterStatistics(STAT_EQUITY_DDREL_PERCENT),pf=TesterStatistics(STAT_PROFIT_FACTOR);
 if(n<100||p<=0||dd>10||pf<1.5)return -1000000+MathMin(0,p);
 return p/(1+dd);
}
