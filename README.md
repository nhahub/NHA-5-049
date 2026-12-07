# UK Train Rides Analytics: Delays, Cancellations, Refunds and Peak Hours (SQL Server and Power BI)

DEPI Graduation Project | Track: Junior Data Analyst | Team NHA-5-049

## Description
Analysis of 31,653 UK railway ticket transactions (January to April 2024) to find why delays, cancellations and refunds hurt revenue, and when demand exceeds capacity. The data is cleaned and modeled in SQL Server (staging layer and star schema), and a five-page interactive Power BI dashboard turns the findings into actions: each page shows the problem next to its fix.

## Key Numbers
- 31,653 trips and £741,921 in revenue
- 2,292 delayed trips (7.2%), 1,880 cancelled trips (5.9%)
- 1,118 refund requests: 26.8% of affected trips, £38,702 refunded
- 63.9% of tickets are sold in crowded hours

Success rates and savings estimates come from a simulated customer survey (an assumption). All other figures come directly from `railway.csv`.

## Dashboard Pages
1. Cover
2. Delays
3. Cancellations
4. Refunds
5. Peak Hours

## Team Members
1. Ahmed Nasser Abdelmoghney Jafer (Project Leader): SQL data warehouse, Power BI model, Delays and Refunds pages
2. Mohamed Baligh Mahmoud Ateya: Cover page, navigation and documentation
3. Aliaa Saeed Abd Elaziz Sarhan: Cancellations page
4. Seba Ahmed Adel Yehia: Peak Hours page
5. Omar Mahmoud Attia Khattab
6. Eman Ahmed Ebrahim Kenawy

## Repository Structure
- 01-Project-Planning: scope, team roles, timeline, tools and risks
- 02-Literature-Review: review of similar work
- 03-Requirements-Gathering: problem statement, KPIs, requirements and data dictionary
- 04-System-Analysis-and-Design: star schema, use case, data flow and deployment diagrams, UI guidelines
- 05-Implementation: SQL Server script, Power BI file (.pbix), source data and test script (see its README for setup)
- 06-Final-Presentation-and-Reports: presentation, info-graphic, testing report, user manual and dashboard export

## Tools
SQL Server (T-SQL), Power BI, DAX, Excel, GitHub
