#property strict
#include <Trade/Trade.mqh>
CTrade trade;
input bool EnableDemoTrading=false;
input bool EmergencyStop=false;
input bool NewsBlocked=true; // manual news lock, fail closed
input double RiskPercent=0.25;
input double DailyLossPercent=1.0;
input int MaxSpreadPoints=40;
input int StopPoints=300;
input int TrailPoints=300;
input ulong Magic=260122;
input int CooldownBars=4;
input int MaxTradesPerDay=4;
int fast,slow,rsi,h1,h4,atr;
datetime last=0;
int OnInit(){
 if(AccountInfoInteger(ACCOUNT_TRADE_MODE)!=ACCOUNT_TRADE_MODE_DEMO)return INIT_FAILED;
 if(RiskPercent<=0||RiskPercent>1||DailyLossPercent<=0||DailyLossPercent>3||StopPoints<=0||TrailPoints<=0||MaxSpreadPoints<=0)return INIT_PARAMETERS_INCORRECT;
 fast=iMA(_Symbol,PERIOD_M15,20,0,MODE_EMA,PRICE_CLOSE);slow=iMA(_Symbol,PERIOD_M15,50,0,MODE_EMA,PRICE_CLOSE);rsi=iRSI(_Symbol,PERIOD_M15,14,PRICE_CLOSE);
 h1=iMA(_Symbol,PERIOD_H1,50,0,MODE_EMA,PRICE_CLOSE);h4=iMA(_Symbol,PERIOD_H4,50,0,MODE_EMA,PRICE_CLOSE);atr=iATR(_Symbol,PERIOD_M15,14);
 trade.SetExpertMagicNumber(Magic);trade.SetTypeFillingBySymbol(_Symbol);
 return fast==INVALID_HANDLE||slow==INVALID_HANDLE||rsi==INVALID_HANDLE||h1==INVALID_HANDLE||h4==INVALID_HANDLE||atr==INVALID_HANDLE?INIT_FAILED:INIT_SUCCEEDED;
}
void OnDeinit(const int reason){IndicatorRelease(fast);IndicatorRelease(slow);IndicatorRelease(rsi);IndicatorRelease(h1);IndicatorRelease(h4);IndicatorRelease(atr);}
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
 if(PositionSelect(_Symbol)){
 if(PositionGetInteger(POSITION_MAGIC)!=Magic)return;
 bool buy=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY;
 double entry=PositionGetDouble(POSITION_PRICE_OPEN),old=PositionGetDouble(POSITION_SL),tp=PositionGetDouble(POSITION_TP);
 double px=buy?q.bid:q.ask,dist=MathMax(TrailPoints,SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL)+2)*_Point;
 double initialRisk=MathAbs(tp-entry)/2; if(initialRisk>0&&(buy?px-entry:entry-px)>=1.5*initialRisk){
 dist=MathMax(dist,initialRisk);
 double sl=NormalizeDouble(buy?MathMax(entry,px-dist):MathMin(entry,px+dist),_Digits);
 if(old==0||(buy?sl>old:sl<old))trade.PositionModify((ulong)PositionGetInteger(POSITION_TICKET),sl,tp);
 }return;}
 if(NewsBlocked||!EntryGuard()||!DailyGuard()||!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)||!MQLInfoInteger(MQL_TRADE_ALLOWED)||(q.ask-q.bid)/_Point>MaxSpreadPoints)return;
 datetime bar=iTime(_Symbol,PERIOD_M15,0);if(bar==0||bar==last)return;
 double a[1],b[1],c[1];if(CopyBuffer(fast,0,1,1,a)!=1||CopyBuffer(slow,0,1,1,b)!=1||CopyBuffer(rsi,0,1,1,c)!=1)return;last=bar;
 int score=a[0]>b[0]&&c[0]>55&&c[0]<70?100:a[0]<b[0]&&c[0]<45&&c[0]>30?-100:0;
 double x[1],y[1],v[1];if(CopyBuffer(h1,0,1,1,x)!=1||CopyBuffer(h4,0,1,1,y)!=1||CopyBuffer(atr,0,1,1,v)!=1||v[0]<=0)return;
 double close=iClose(_Symbol,PERIOD_M15,1),hi=-DBL_MAX,lo=DBL_MAX;
 for(int i=2;i<=21;i++){double h=iHigh(_Symbol,PERIOD_M15,i),l=iLow(_Symbol,PERIOD_M15,i);if(h<=0||l<=0)return;hi=MathMax(hi,h);lo=MathMin(lo,l);}
 if(score>0&&!(iClose(_Symbol,PERIOD_H1,1)>x[0]&&iClose(_Symbol,PERIOD_H4,1)>y[0]&&close>hi))score=0;
 if(score<0&&!(iClose(_Symbol,PERIOD_H1,1)<x[0]&&iClose(_Symbol,PERIOD_H4,1)<y[0]&&close<lo))score=0;
 Print("INU GOLD RC2 demo score: ",score);if(score==0)return;
 bool buy=score>0;double entry=buy?q.ask:q.bid;
 double dist=MathMax(StopPoints,SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL)+MaxSpreadPoints+2)*_Point;
 dist=MathMax(dist,1.5*v[0]);
 double sl=NormalizeDouble(entry+(buy?-dist:dist),_Digits),tp=NormalizeDouble(entry+(buy?2*dist:-2*dist),_Digits);
 double loss;if(!OrderCalcProfit(buy?ORDER_TYPE_BUY:ORDER_TYPE_SELL,_Symbol,1,entry,sl,loss)||loss>=0)return;
 double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);if(step<=0)return;
 double volume=MathFloor(AccountInfoDouble(ACCOUNT_EQUITY)*RiskPercent/100/(-loss)/step)*step;
 volume=MathMin(volume,SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX));if(volume<SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN))return;
 bool sent=buy?trade.Buy(volume,_Symbol,0,sl,tp):trade.Sell(volume,_Symbol,0,sl,tp);Print("INU demo order ",sent," retcode ",trade.ResultRetcode());
}
