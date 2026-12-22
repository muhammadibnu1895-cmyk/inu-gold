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
int fast,slow,rsi;
datetime last=0;
int OnInit(){
 if(AccountInfoInteger(ACCOUNT_TRADE_MODE)!=ACCOUNT_TRADE_MODE_DEMO)return INIT_FAILED;
 if(RiskPercent<=0||RiskPercent>1||DailyLossPercent<=0||DailyLossPercent>3||StopPoints<=0||TrailPoints<=0||MaxSpreadPoints<=0)return INIT_PARAMETERS_INCORRECT;
 fast=iMA(_Symbol,PERIOD_M15,20,0,MODE_EMA,PRICE_CLOSE);slow=iMA(_Symbol,PERIOD_M15,50,0,MODE_EMA,PRICE_CLOSE);rsi=iRSI(_Symbol,PERIOD_M15,14,PRICE_CLOSE);
 trade.SetExpertMagicNumber(Magic);trade.SetTypeFillingBySymbol(_Symbol);
 return fast==INVALID_HANDLE||slow==INVALID_HANDLE||rsi==INVALID_HANDLE?INIT_FAILED:INIT_SUCCEEDED;
}
void OnDeinit(const int reason){IndicatorRelease(fast);IndicatorRelease(slow);IndicatorRelease(rsi);}
bool DailyGuard(){
 MqlDateTime d;TimeToStruct(TimeCurrent(),d);d.hour=0;d.min=0;d.sec=0;
 if(!HistorySelect(StructToTime(d),TimeCurrent()))return false;
 double pnl=0;for(int i=0;i<HistoryDealsTotal();i++){ulong t=HistoryDealGetTicket(i);pnl+=HistoryDealGetDouble(t,DEAL_PROFIT)+HistoryDealGetDouble(t,DEAL_SWAP)+HistoryDealGetDouble(t,DEAL_COMMISSION)+HistoryDealGetDouble(t,DEAL_FEE);}
 double bal=AccountInfoDouble(ACCOUNT_BALANCE),eq=AccountInfoDouble(ACCOUNT_EQUITY);
 return MathMin(pnl,pnl+eq-bal)>-MathMax(0,bal-pnl)*DailyLossPercent/100;
}
void OnTick(){
 if(AccountInfoInteger(ACCOUNT_TRADE_MODE)!=ACCOUNT_TRADE_MODE_DEMO||!TerminalInfoInteger(TERMINAL_CONNECTED)||!EnableDemoTrading||EmergencyStop)return;
 MqlTick q;if(!SymbolInfoTick(_Symbol,q)||q.ask<=q.bid||TimeCurrent()-q.time>30)return;
 if(PositionSelect(_Symbol)){
 if(PositionGetInteger(POSITION_MAGIC)!=Magic)return;
 bool buy=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY;
 double entry=PositionGetDouble(POSITION_PRICE_OPEN),old=PositionGetDouble(POSITION_SL),tp=PositionGetDouble(POSITION_TP);
 double px=buy?q.bid:q.ask,dist=MathMax(TrailPoints,SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL)+2)*_Point;
 if((buy?px-entry:entry-px)>=dist){
 double sl=NormalizeDouble(buy?MathMax(entry,px-dist):MathMin(entry,px+dist),_Digits);
 if(old==0||(buy?sl>old:sl<old))trade.PositionModify((ulong)PositionGetInteger(POSITION_TICKET),sl,tp);
 }return;}
 if(NewsBlocked||!DailyGuard()||!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)||!MQLInfoInteger(MQL_TRADE_ALLOWED)||(q.ask-q.bid)/_Point>MaxSpreadPoints)return;
 datetime bar=iTime(_Symbol,PERIOD_M15,0);if(bar==0||bar==last)return;
 double a[1],b[1],c[1];if(CopyBuffer(fast,0,1,1,a)!=1||CopyBuffer(slow,0,1,1,b)!=1||CopyBuffer(rsi,0,1,1,c)!=1)return;last=bar;
 int score=a[0]>b[0]&&c[0]>55&&c[0]<70?100:a[0]<b[0]&&c[0]<45&&c[0]>30?-100:0;
 Print("INU GOLD demo score: ",score);if(score==0)return;
 bool buy=score>0;double entry=buy?q.ask:q.bid;
 double dist=MathMax(StopPoints,SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL)+MaxSpreadPoints+2)*_Point;
 double sl=NormalizeDouble(entry+(buy?-dist:dist),_Digits),tp=NormalizeDouble(entry+(buy?2*dist:-2*dist),_Digits);
 double loss;if(!OrderCalcProfit(buy?ORDER_TYPE_BUY:ORDER_TYPE_SELL,_Symbol,1,entry,sl,loss)||loss>=0)return;
 double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);if(step<=0)return;
 double volume=MathFloor(AccountInfoDouble(ACCOUNT_EQUITY)*RiskPercent/100/(-loss)/step)*step;
 volume=MathMin(volume,SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX));if(volume<SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN))return;
 bool sent=buy?trade.Buy(volume,_Symbol,0,sl,tp):trade.Sell(volume,_Symbol,0,sl,tp);Print("INU demo order ",sent," retcode ",trade.ResultRetcode());
}
