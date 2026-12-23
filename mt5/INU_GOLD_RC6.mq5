#property strict
#property version "3.06"
#include <Trade/Trade.mqh>
CTrade trade;
enum ResearchStrategy { TREND=0, BREAKOUT=1, PULLBACK=2, MEAN_REVERSION=3, LIQUIDITY_SWEEP=4, ADAPTIVE=5, BOLLINGER=6, RSI_REVERSAL=7 };
input ResearchStrategy Strategy=TREND;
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
input ulong Magic=260126;
input int CooldownBars=4;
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
 fast=iMA(_Symbol,PERIOD_M15,20,0,MODE_EMA,PRICE_CLOSE);slow=iMA(_Symbol,PERIOD_M15,50,0,MODE_EMA,PRICE_CLOSE);rsi=iRSI(_Symbol,PERIOD_M15,14,PRICE_CLOSE);
 h1=iMA(_Symbol,PERIOD_H1,50,0,MODE_EMA,PRICE_CLOSE);h4=iMA(_Symbol,PERIOD_H4,50,0,MODE_EMA,PRICE_CLOSE);atr=iATR(_Symbol,PERIOD_M15,14);
 adx=iADX(_Symbol,PERIOD_M15,14);
 bands=iBands(_Symbol,PERIOD_M15,20,0,BandDeviation,PRICE_CLOSE);
 Print("INU GOLD RC6 initialized");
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
 }return count<MaxTradesPerDay&&TimeCurrent()-latest>=CooldownBars*900;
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
 if(!HistorySelectByPosition(id)){Print("RC6 history unavailable; broker SL retained");continue;}
 for(int j=0;j<HistoryDealsTotal();j++){
 ulong deal=HistoryDealGetTicket(j);
 net+=HistoryDealGetDouble(deal,DEAL_COMMISSION)+HistoryDealGetDouble(deal,DEAL_FEE)+HistoryDealGetDouble(deal,DEAL_PROFIT)+HistoryDealGetDouble(deal,DEAL_SWAP);
 }
 if(net>=NetProfitTargetUSD||net<=-MaxLossUSD){
 bool ok=trade.PositionClose(ticket,MaxDeviationPoints);
 Print("RC6 close estimated net=",net," accepted=",ok," retcode=",trade.ResultRetcode()," fill=",trade.ResultPrice());
 }
 }
 if(occupied)return;
 if(NewsBlocked||!EntryGuard()||!DailyGuard()||!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)||!MQLInfoInteger(MQL_TRADE_ALLOWED)||(q.ask-q.bid)/_Point>MaxSpreadPoints)return;
 MqlDateTime session;TimeToStruct(TimeCurrent(),session);if(session.hour<SessionStart||session.hour>=SessionEnd)return;
 datetime bar=iTime(_Symbol,PERIOD_M15,0);if(bar==0||bar==last)return;
 double a[1],b[1],c[1];if(CopyBuffer(fast,0,1,1,a)!=1||CopyBuffer(slow,0,1,1,b)!=1||CopyBuffer(rsi,0,1,1,c)!=1)return;last=bar;
 int score=a[0]>b[0]&&c[0]>50&&c[0]<70?100:a[0]<b[0]&&c[0]<50&&c[0]>30?-100:0;
 double x[1],y[1],v[1];if(CopyBuffer(h1,0,1,1,x)!=1||CopyBuffer(h4,0,1,1,y)!=1||CopyBuffer(atr,0,1,1,v)!=1||v[0]<=0)return;
 double close=iClose(_Symbol,PERIOD_M15,1),hi=-DBL_MAX,lo=DBL_MAX;
 for(int i=3;i<=22;i++){double h=iHigh(_Symbol,PERIOD_M15,i),l=iLow(_Symbol,PERIOD_M15,i);if(h<=0||l<=0)return;hi=MathMax(hi,h);lo=MathMin(lo,l);}
 double strength[1];if(CopyBuffer(adx,0,1,1,strength)!=1||!MathIsValidNumber(strength[0]))return;
 double prev=iClose(_Symbol,PERIOD_M15,2),o=iOpen(_Symbol,PERIOD_M15,1),l=iLow(_Symbol,PERIOD_M15,1),h=iHigh(_Symbol,PERIOD_M15,1),tol=v[0]*RetestATR;
 bool up=prev>hi&&l<=hi+tol&&l>=hi-tol&&close>hi&&close>o;
 bool down=prev<lo&&h>=lo-tol&&h<=lo+tol&&close<lo&&close<o;
 bool bull=a[0]>b[0]&&iClose(_Symbol,PERIOD_H1,1)>x[0]&&iClose(_Symbol,PERIOD_H4,1)>y[0];
 bool bear=a[0]<b[0]&&iClose(_Symbol,PERIOD_H1,1)<x[0]&&iClose(_Symbol,PERIOD_H4,1)<y[0];
 bool trending=strength[0]>=MinADX,ranging=strength[0]<=RangeADX;
 double pf[1];if(CopyBuffer(fast,0,2,1,pf)!=1)return;
 score=0;
 double upper[1],lower[1],oldUpper[1],oldLower[1],oldRSI[1];
 if(CopyBuffer(bands,1,1,1,upper)!=1||CopyBuffer(bands,2,1,1,lower)!=1||CopyBuffer(bands,1,2,1,oldUpper)!=1||CopyBuffer(bands,2,2,1,oldLower)!=1||CopyBuffer(rsi,0,2,1,oldRSI)!=1)return;
 int trendSignal=trending&&bull&&prev<=pf[0]&&close>a[0]?100:trending&&bear&&prev>=pf[0]&&close<a[0]?-100:0;
 int rangeSignal=ranging&&prev<oldLower[0]&&close>lower[0]?100:ranging&&prev>oldUpper[0]&&close<upper[0]?-100:0;
 switch(Strategy){
 case ADAPTIVE: score=trending?trendSignal:rangeSignal;break;
 case BOLLINGER: score=rangeSignal;break;
 case RSI_REVERSAL: if(ranging&&oldRSI[0]<30&&c[0]>=30)score=100;else if(ranging&&oldRSI[0]>70&&c[0]<=70)score=-100;break;
 case TREND: if(trending&&bull&&prev<=pf[0]&&close>a[0])score=100;else if(trending&&bear&&prev>=pf[0]&&close<a[0])score=-100;break;
 case BREAKOUT: if(trending&&bull&&close>MathMax(hi,iHigh(_Symbol,PERIOD_M15,2)))score=100;else if(trending&&bear&&close<MathMin(lo,iLow(_Symbol,PERIOD_M15,2)))score=-100;break;
 case PULLBACK: if(trending&&bull&&up)score=100;else if(trending&&bear&&down)score=-100;break;
 case MEAN_REVERSION: if(ranging&&c[0]<35&&close<b[0]-v[0]&&close>o)score=100;else if(ranging&&c[0]>65&&close>b[0]+v[0]&&close<o)score=-100;break;
 case LIQUIDITY_SWEEP: if(l<MathMin(lo,iLow(_Symbol,PERIOD_M15,2))&&close>lo&&close>o)score=100;else if(h>MathMax(hi,iHigh(_Symbol,PERIOD_M15,2))&&close<hi&&close<o)score=-100;break;
 }
 Print("INU GOLD RC6 demo score: ",score);if(score==0||(Direction==BUY_ONLY&&score<0)||(Direction==SELL_ONLY&&score>0))return;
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
 if(volume<SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN)){Print("RC6 skip: minimum lot exceeds budget");return;}
 double check,margin;ENUM_ORDER_TYPE side=buy?ORDER_TYPE_BUY:ORDER_TYPE_SELL;
 if(!OrderCalcProfit(side,_Symbol,volume,worstEntry,sl,check)||check>=0||-check>budget+0.000001){Print("RC6 skip: risk validation");return;}
 if(!OrderCalcMargin(side,_Symbol,volume,entry,margin)||margin>AccountInfoDouble(ACCOUNT_MARGIN_FREE)){Print("RC6 skip: margin");return;}
 Print("RC6 planned loss ",-check," budget ",budget," volume ",volume," quote ",entry," worst entry ",worstEntry," sl ",sl," tp ",tp);
 bool sent=buy?trade.Buy(volume,_Symbol,0,sl,tp):trade.Sell(volume,_Symbol,0,sl,tp);Print("INU demo order ",sent," retcode ",trade.ResultRetcode()," fill ",trade.ResultPrice()," order ",trade.ResultOrder()," deal ",trade.ResultDeal());
}

void OnTradeTransaction(const MqlTradeTransaction &trans,const MqlTradeRequest &request,const MqlTradeResult &result){
 if(!AuditDeals||trans.type!=TRADE_TRANSACTION_DEAL_ADD||!HistoryDealSelect(trans.deal))return;
 if(HistoryDealGetInteger(trans.deal,DEAL_MAGIC)!=(long)Magic||HistoryDealGetString(trans.deal,DEAL_SYMBOL)!=_Symbol)return;
 Print("RC6 AUDIT deal=",trans.deal," position=",HistoryDealGetInteger(trans.deal,DEAL_POSITION_ID)," reason=",HistoryDealGetInteger(trans.deal,DEAL_REASON)," price=",HistoryDealGetDouble(trans.deal,DEAL_PRICE)," pnl=",HistoryDealGetDouble(trans.deal,DEAL_PROFIT)+HistoryDealGetDouble(trans.deal,DEAL_COMMISSION)+HistoryDealGetDouble(trans.deal,DEAL_SWAP)+HistoryDealGetDouble(trans.deal,DEAL_FEE));
}
double OnTester(){
 double n=TesterStatistics(STAT_TRADES),p=TesterStatistics(STAT_PROFIT),dd=TesterStatistics(STAT_EQUITY_DDREL_PERCENT),pf=TesterStatistics(STAT_PROFIT_FACTOR);
 if(n<100||p<=0||dd>10||pf<1.5)return -1000000+MathMin(0,p);
 return p/(1+dd);
}
