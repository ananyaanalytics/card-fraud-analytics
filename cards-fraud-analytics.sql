CREATE DATABASE CARDFRAUD_ANALYTICS;
USE CARDFRAUD_ANALYTICS;
SELECT * FROM CARD_FRAUD_ANALYTICS1;
WITH SourceData AS (
SELECT
Transaction_ID,
Transaction_Time,
Channel,
Card_Type,
Region,
Merchant_Category,
Home_Country,
Txn_Country,
Known_Device,
CAST(Fraud_Flag AS int) AS Fraud_Flag,
CAST(Posted_Flag AS int) AS Posted_Flag,
CAST(Transaction_Amount AS decimal(19, 2)) AS Transaction_Amount,
Avg_Amount_30D,
Distance_Prev_Km,
Minutes_Since_Prev,
CAST(Recovered_Amount AS decimal(19, 2)) AS Recovered_Amount
FROM dbo.CARD_FRAUD_ANALYTICS1),
Calculations AS (SELECT
s.*,
 -- Q1
Transaction_Amount - Avg_Amount_30D AS Amount_Deviation,
-- Q2
1.0 * Transaction_Amount / NULLIF(Avg_Amount_30D, 0)AS Amount_Multiple,
-- Q3
60.0 * Distance_Prev_Km / NULLIF(Minutes_Since_Prev, 0)AS Implied_Speed_Kmh,
-- Q4
Transaction_Amount * Fraud_Flag * Posted_Flag AS Gross_Fraud_Loss,
-- Q7
CAST(Transaction_Time AS date) AS Txn_Date,DATEPART(HOUR, Transaction_Time) AS Txn_Hour,
-- Q8
CASE
WHEN UPPER(TRIM(Txn_Country)) <> UPPER(TRIM(Home_Country))
THEN 'Yes'
ELSE 'No'
END AS Cross_Border
FROM SourceData AS s
),
Loss AS (
    SELECT
        c.*,
        -- Q5
        Gross_Fraud_Loss - Recovered_Amount AS Net_Fraud_Loss
    FROM Calculations AS c
)
SELECT l.*,
-- Q6
1.0 * Net_Fraud_Loss / NULLIF(Transaction_Amount, 0) AS Net_Loss_Share,
-- Q9
CASE
  WHEN Txn_Hour = 23 OR Txn_Hour BETWEEN 0 AND 5 THEN 'Night'
   ELSE 'Day'
   END AS Time_Band,
-- Q10
CASE
    WHEN (Amount_Multiple >= 3
        AND (UPPER(TRIM(CAST(Known_Device AS varchar(20)))) IN ('NO', '0')
         OR Cross_Border = 'Yes'))
          OR Implied_Speed_Kmh > 900
    THEN 'Review'
    ELSE 'Normal'
    END AS Review_Flag,
    -- Q11: Numeric ratio and a display column
    Recovered_Amount / NULLIF(Gross_Fraud_Loss, 0) AS Recovery_Rate,
    CASE
        WHEN Gross_Fraud_Loss = 0 THEN 'Not Applicable'
        WHEN Gross_Fraud_Loss IS NULL OR Recovered_Amount IS NULL THEN NULL
        ELSE CONCAT(
        CAST(100.0 * Recovered_Amount / NULLIF(Gross_Fraud_Loss, 0)AS decimal(19, 2)), '%')
    END AS Recovery_Rate_Display
INTO #CardFraudAnalysis
FROM Loss AS l;

SELECT TOP (10) *
FROM #CardFraudAnalysis
ORDER BY Transaction_ID;

-- Q12: Confirmed fraudulent, posted Online transactions
SELECT
    COUNT(CASE
        WHEN Fraud_Flag = 1 AND Posted_Flag = 1
             AND UPPER(TRIM(Channel)) = 'ONLINE'
        THEN 1
    END) AS Transaction_Count,
    CAST(COALESCE(SUM(CASE
        WHEN Fraud_Flag = 1 AND Posted_Flag = 1
             AND UPPER(TRIM(Channel)) = 'ONLINE'
        THEN Net_Fraud_Loss
    END), 0) AS decimal(19, 2)) AS Total_Net_Fraud_Loss
FROM #CardFraudAnalysis;

-- Q13: Transaction volume and fraud frequency by Channel
SELECT
    CASE WHEN GROUPING(Channel) = 1 THEN 'Grand Total'
         ELSE Channel END AS Channel,
    COUNT(*) AS Transaction_Count,
    SUM(Fraud_Flag) AS Fraud_Count,
    SUM(Transaction_Amount) AS Total_Transaction_Amount,
    CAST(100.0 * SUM(Fraud_Flag) / NULLIF(COUNT(*), 0)
         AS decimal(9, 2)) AS Fraud_Frequency_Pct
FROM #CardFraudAnalysis
GROUP BY GROUPING SETS ((Channel), ())
ORDER BY GROUPING(Channel), Channel;

-- Q14: Loss by Card_Type, highest net loss first
SELECT
    Card_Type,
    SUM(Gross_Fraud_Loss) AS Total_Gross_Fraud_Loss,
    SUM(Recovered_Amount) AS Total_Recovered_Amount,
    SUM(Net_Fraud_Loss) AS Total_Net_Fraud_Loss
FROM #CardFraudAnalysis
GROUP BY Card_Type
ORDER BY SUM(Net_Fraud_Loss) DESC, Card_Type;

-- Q15: Loss by Region and Cross_Border, highest combination first
SELECT
    Region,
    Cross_Border,
    SUM(Fraud_Flag) AS Fraud_Count,
    SUM(Net_Fraud_Loss) AS Total_Net_Fraud_Loss
FROM #CardFraudAnalysis
GROUP BY Region, Cross_Border
ORDER BY SUM(Net_Fraud_Loss) DESC, Region, Cross_Border;

-- Q16: Daily totals in date order, with the highest-loss date marked
WITH DailyLoss AS (
    SELECT
        Txn_Date,
        SUM(Fraud_Flag) AS Fraud_Count,
        SUM(Net_Fraud_Loss) AS Total_Net_Fraud_Loss
    FROM #CardFraudAnalysis
    GROUP BY Txn_Date
)
SELECT
    Txn_Date,
    Fraud_Count,
    Total_Net_Fraud_Loss,
    CASE
        WHEN Total_Net_Fraud_Loss = MAX(Total_Net_Fraud_Loss) OVER ()
        THEN 'Highest daily loss'
    END AS Result
FROM DailyLoss
ORDER BY Txn_Date;

-- Q17: Top five merchant categories by net fraud loss
SELECT TOP (5)
Merchant_Category,
SUM(Gross_Fraud_Loss) AS Total_Gross_Fraud_Loss,
SUM(Recovered_Amount) AS Total_Recovered_Amount,
SUM(Net_Fraud_Loss) AS Total_Net_Fraud_Loss
FROM #CardFraudAnalysis
GROUP BY Merchant_Category
ORDER BY SUM(Net_Fraud_Loss) DESC, Merchant_Category;
-- Q18A: Confusion table
SELECT
CASE WHEN GROUPING(Review_Flag) = 1 THEN 'Grand Total'
ELSE Review_Flag END AS Review_Flag,
COUNT(CASE WHEN Fraud_Flag = 0 THEN Transaction_ID END) AS Fraud_0,
COUNT(CASE WHEN Fraud_Flag = 1 THEN Transaction_ID END) AS Fraud_1,
COUNT(Transaction_ID) AS Total_Transactions
FROM #CardFraudAnalysis
GROUP BY GROUPING SETS ((Review_Flag), ())
ORDER BY GROUPING(Review_Flag), Review_Flag;

-- Q18B: Review metrics
WITH ReviewCounts AS (
SELECT
COUNT(CASE WHEN Review_Flag = 'Review' AND Fraud_Flag = 1
THEN Transaction_ID END) AS Fraud_Caught,
COUNT(CASE WHEN Review_Flag = 'Review'
THEN Transaction_ID END) AS Total_Reviewed,
COUNT(CASE WHEN Fraud_Flag = 1
THEN Transaction_ID END) AS Total_Fraud,
COUNT(CASE WHEN Review_Flag = 'Review' AND Fraud_Flag = 0
THEN Transaction_ID END) AS False_Positives,
COUNT(CASE WHEN Review_Flag = 'Normal' AND Fraud_Flag = 1
THEN Transaction_ID END) AS Missed_Fraud
FROM #CardFraudAnalysis
)
SELECT
    Fraud_Caught,
    Total_Reviewed,
    Total_Fraud,
    False_Positives,
    Missed_Fraud,
    CAST(100.0 * Fraud_Caught / NULLIF(Total_Reviewed, 0)
         AS decimal(9, 2)) AS Review_Precision_Pct,
    CAST(100.0 * Fraud_Caught / NULLIF(Total_Fraud, 0)
         AS decimal(9, 2)) AS Recall_Pct
FROM ReviewCounts;
