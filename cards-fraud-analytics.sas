LIBNAME SSN2 '/home/u64635364/BATCH202604/CARDFRAUDANALYTICS/A3.SAS_DATASET';
RUN;
OPTIONS VALIDVARNAME=V7;
PROC IMPORT OUT= SSN2.CARDFRAUD_ANALYTICS
DATAFILE= '/home/u64635364/BATCH202604/CARDFRAUDANALYTICS/A3.SAS_DATASET/CARD FRAUD ANALYTICS ANANYA.xlsx'
DBMS=XLSX REPLACE;
SHEET='CARD_FRAUD_ANALYTICS';
RUN;

PROC CONTENTS DATA= SSN2.CARDFRAUD_ANALYTICS;
RUN;

DATA SSN2.CARDFRAUD_ANALYTICS_V1;
length Cross_Border $3 Time_Band $5 Review_Flag $6
Recovery_Rate_Display $14;
SET SSN2.CARDFRAUD_ANALYTICS(drop=Recovery_Rate);

/* Q1 */
AMOUNT_DEVIATION=Transaction_Amount-Avg_Amount_30D;

/* Q2-Create Amount_Multiple as Transaction_Amount divided by Avg_Amount_30D. Explain what a value of 4 means. */
IF NOT MISSING(Avg_Amount_30D) and Avg_Amount_30D ne 0 THEN
        Amount_Multiple = Transaction_Amount / Avg_Amount_30D;
        
/* Q3-Create Implied_Speed_Kmh as Distance_Prev_Km divided by Minutes_Since_Prev, multiplied by 60. All time intervals are positive. */
if Minutes_Since_Prev > 0 then
        Implied_Speed_Kmh = (Distance_Prev_Km / Minutes_Since_Prev) * 60;

/* Q4-Create Gross_Fraud_Loss as Transaction_Amount multiplied by Fraud_Flag and Posted_Flag.  */
/* Explain why blocked fraud attempts have no posted loss. */

Gross_Fraud_Loss = Transaction_Amount * Fraud_Flag * Posted_Flag;

/* Q5: Net fraud loss */
Net_Fraud_Loss = Gross_Fraud_Loss - Recovered_Amount;

/* Q6-Create Net_Loss_Share as Net_Fraud_Loss divided by Transaction_Amount. All transaction amounts are positive.     */
if Transaction_Amount > 0 then
Net_Loss_Share = Net_Fraud_Loss / Transaction_Amount;
        
/* Q7-Create Net_Loss_Share as Net_Fraud_Loss divided by Transaction_Amount.
All transaction amounts are positive.     */
Txn_Date = datepart(Transaction_Time);
Txn_Hour = hour(timepart(Transaction_Time));    

/* Q8-Create Txn_Date as a date without the time, and 
Txn_Hour as an integer from 0 to 23, using Excel functions.    */
 /* Q8: Compare transaction country and home country. */
if upcase(strip(Txn_Country)) ne upcase(strip(Home_Country)) then
Cross_Border = 'Yes';
else Cross_Border = 'No';

 /* Q9: Night is 23:00 through 05:59. */
if Txn_Hour = 23 or (Txn_Hour >= 0 and Txn_Hour <= 5) then
Time_Band = 'Night';
else Time_Band = 'Day';

/* Q10: Apply the review rule using transaction features. */
if (Amount_Multiple >= 3 and
(upcase(strip(vvalue(Known_Device))) in ('NO', '0')
or Cross_Border = 'Yes'))
or Implied_Speed_Kmh > 900 then
Review_Flag = 'Review';
else Review_Flag = 'Normal';

/* Q11: Keep a numeric ratio and a display value. */
if Gross_Fraud_Loss = 0 then
Recovery_Rate_Display = 'Not Applicable';
else if not missing(Gross_Fraud_Loss) and not missing(Recovered_Amount) then do;
Recovery_Rate = Recovered_Amount / Gross_Fraud_Loss;
Recovery_Rate_Display = strip(put(Recovery_Rate, percent12.2));
end;
format Txn_Date date9.
Transaction_Amount Avg_Amount_30D Amount_Deviation
Gross_Fraud_Loss Recovered_Amount Net_Fraud_Loss comma16.2
Amount_Multiple Implied_Speed_Kmh 12.2
Net_Loss_Share Recovery_Rate percent12.2;
run;

proc print data=SSN2.CARDFRAUD_ANALYTICS_V1;
    var Transaction_ID Amount_Deviation Amount_Multiple Implied_Speed_Kmh
        Gross_Fraud_Loss Net_Fraud_Loss Net_Loss_Share Txn_Date Txn_Hour
        Cross_Border Time_Band Review_Flag Recovery_Rate_Display;
run;   

/* Q12     */
proc sql;
select
count(case
when Fraud_Flag = 1 and Posted_Flag = 1
 and upcase(strip(Channel)) = 'ONLINE'
then 1
end) as Transaction_Count,
coalesce(sum(case
when Fraud_Flag = 1 and Posted_Flag = 1
and upcase(strip(Channel)) = 'ONLINE'
then Net_Fraud_Loss
end), 0) as Total_Net_Fraud_Loss format=comma16.2
from SSN2.CARDFRAUD_ANALYTICS_V1;
quit;    
    
/*  Q13    */
proc sql;
select Channel,
count(Transaction_ID) as Transaction_Count,
sum(Fraud_Flag) as Fraud_Count,
sum(Transaction_Amount) as Total_Amount format=comma16.2,
case when calculated Transaction_Count > 0 then
calculated Fraud_Count / calculated Transaction_Count
end as Fraud_Frequency format=percent10.2
from SSN2.CARDFRAUD_ANALYTICS_V1
group by Channel
order by Channel;
quit;   
   
/* Q14    */

proc sql;
select Card_Type,
sum(Gross_Fraud_Loss) as Gross_Loss format=comma16.2,
sum(Recovered_Amount) as Recovered format=comma16.2,
sum(Net_Fraud_Loss) as Net_Loss format=comma16.2
from SSN2.CARDFRAUD_ANALYTICS_V1
group by Card_Type
order by Net_Loss desc, Card_Type;
quit;  
   
/* Q15   */
   
proc sql;
select Region,
Cross_Border,
sum(Fraud_Flag) as Fraud_Count,
sum(Net_Fraud_Loss) as Net_Loss format=comma16.2
from SSN2.CARDFRAUD_ANALYTICS_V1
group by Region, Cross_Border
order by Net_Loss desc, Region, Cross_Border;
quit;   
   
/* Q16   */
   
proc sql;
create table work.q16_daily_loss as
select Txn_Date format=date9.,
sum(Fraud_Flag) as Fraud_Count,
 sum(Net_Fraud_Loss) as Net_Loss format=comma16.2
from SSN2.CARDFRAUD_ANALYTICS_V1
group by Txn_Date;
select Txn_Date,
Fraud_Count,
Net_Loss,
case
when Net_Loss = (select max(Net_Loss)
from work.q16_daily_loss)
then 'Highest daily loss'
else ' '
end as Result
from work.q16_daily_loss
order by Txn_Date;
quit;   
 
/* Q17 */
proc sql outobs=5;
select Merchant_Category,
sum(Gross_Fraud_Loss) as Gross_Loss format=comma16.2,
sum(Recovered_Amount) as Recovered format=comma16.2,
sum(Net_Fraud_Loss) as Net_Loss format=comma16.2
from SSN2.CARDFRAUD_ANALYTICS_V1
group by Merchant_Category
order by Net_Loss desc, Merchant_Category;
quit;
 
/* Q18  */

proc freq data=SSN2.CARDFRAUD_ANALYTICS_V1;
where not missing(Transaction_ID);
tables Review_Flag * Fraud_Flag / norow nocol nopercent;
run; 
    


proc sql;
select
count(case when upcase(Review_Flag) = 'REVIEW'
and Fraud_Flag = 1
then Transaction_ID end) as Fraud_Caught,
count(case when upcase(Review_Flag) = 'REVIEW'
then Transaction_ID end) as Total_Reviewed,
count(case when Fraud_Flag = 1
then Transaction_ID end) as Total_Fraud,
count(case when upcase(Review_Flag) = 'REVIEW'
and Fraud_Flag = 0
then Transaction_ID end) as False_Positives,
count(case when upcase(Review_Flag) = 'NORMAL'
and Fraud_Flag = 1
then Transaction_ID end) as Missed_Fraud,
case when calculated Total_Reviewed > 0 then
calculated Fraud_Caught / calculated Total_Reviewed
end as Review_Precision format=percent10.2,
case when calculated Total_Fraud > 0 then
calculated Fraud_Caught / calculated Total_Fraud
end as Recall format=percent10.2
from SSN2.CARDFRAUD_ANALYTICS_V1;
quit;



    