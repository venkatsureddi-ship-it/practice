
WITH
customer_base AS (
    SELECT
    distinct
        fa.report_date,
        da.sfdc_account_id,
        da.account_name,
        ds.segment_group,
        da.avatax_accountid,
        -- fs.subscription_id, ----for each subscription we need to calculate the tier, or all the subscritions of a customer will have only one tier?
        fs.subscription_tier,
        -- dp.product_key,--two different product keys has two different tiers?
        dp.standalone_product,
        dp.product_family,

    FROM analytics_prod_mart.mart.factarr fa
    LEFT JOIN analytics_prod_mart.mart.factsubscriptionsdaily fs
        ON fs.subscription_key = fa.subscription_key
        AND fs.report_date = fa.report_date
    LEFT JOIN analytics_prod_mart.mart.dimproduct dp
        ON fa.product_key = dp.product_key
    left join analytics_prod_mart.mart.dimcontract dc
        ON fa.contract_key = dc.contract_key
    LEFT JOIN analytics_prod_mart.mart.dimaccount da
        ON da.account_key = fa.account_key
    LEFT JOIN analytics_prod_mart.mart.dimsegment ds
        ON ds.segment_key = da.segment_key
    WHERE fa.arr_usd > 0
      AND fa.report_date = '2025-11-30'
      AND dp.product_family IN ('CORE RETURNS PLATFORM','CORE AVATAX PLATFORM')
      AND da.sfdc_account_id <> '-1'
    -- group by all

)
-- Select count(distinct sfdc_account_id) as Total_Customers from customer_base group by all;
-- select * from customer_base where sfdc_account_id ='0015a000039lQDvAAM';

,with_sst_flag AS (
    SELECT
    distinct
        report_date,
        sfdc_account_id,
        Account_name,
        segment_group,
        avatax_accountid,
        product_family,
        -- sum(subscription_tier) over(partition by sfdc_account_id,product_family) as Tier,
        max(subscription_tier) over(partition by sfdc_account_id,product_family) as Tier,
        CASE
            WHEN MAX(CASE WHEN standalone_product = 'SST AND CSP RETURNS' THEN 1 ELSE 0 END)
                 OVER (PARTITION BY sfdc_account_id) = 1
            THEN 'SST_Customer'
            ELSE 'Non_SST_Customer' END AS sst_customer_flag,
           case when  MAX(CASE WHEN product_family = 'CORE RETURNS PLATFORM' THEN 1 ELSE 0 END)
                 OVER (PARTITION BY sfdc_account_id) =0 then 'Avatax'
                 when MAX(CASE WHEN product_family = 'CORE AVATAX PLATFORM' THEN 1 ELSE 0 END)
                 OVER (PARTITION BY sfdc_account_id) =0 then 'Returns'
                 else 'Both' end as family_category


    FROM customer_base

)

-- select * from with_sst_flag where sfdc_account_id ='0014000000Szix4AAB' ;
,customer_data as (
    SELECT
        report_date,
        sfdc_account_id,
        max(account_name) as account_name,
        max(segment_group) as segment_group,
        max(avatax_accountid) as avatax_accountid,
        max(case when product_family ='CORE RETURNS PLATFORM' then tier else 0 end) as Return_Tier,
        max(case when product_family ='CORE AVATAX PLATFORM' then tier else 0 end) as Avatax_Tier,
        max(sst_customer_flag) as sst_customer_flag,
        max(family_category) as family_category
    FROM with_sst_flag
    GROUP BY ALL

)

-- select * from customer_data where sfdc_account_id ='0014000000Szix4AAB';
-- sfdc_account_id ='0010b00001rLW9uAAG';

,account_returns as (
    Select
    distinct
        c.report_date,
        c.sfdc_account_id,
        c.avatax_accountid,
        c.account_name,
        -- c.website,
        c.segment_group,
        -- nexustype,
        region,
        c.Return_Tier ,
        c.Avatax_tier,
        sst_customer_flag ,
        family_category,
        -- billingperiod,
        -- totalliability,
        -- totalreturns,
        round(sum(totalliability),2) as TOTAL_LIABILITY,
        sum(totalreturns) AS COUNT_RETURNS,
        sum(case when totalliability > 0 then totalreturns else 0 end) as non_zero_Returns,
        sum(totalcspfees) as TOTAL_CSP_FEES,
        round(div0(Total_csp_fees,total_liability),2) as CSP_Fee_Percent
    --     count(distinct billingperiod) as UNIQUE_BILLINGMONTHS,
    --     round(div0(COUNT_RETURNS,count(distinct region)),2) as AVG_FORMS_PER_STATE

    from  customer_data c
    left join ANALYTICS_PROD_MART.RETURNS_MART.F_FACT_RETURNSCONSOLE_FILING_TASK a on c.avatax_accountid = a.accountid
    where 1=1

        and billingperiod between '2024-12-01' and '2025-11-30'
--         and REGION in (
--             select distinct N.STATE
--             from AVALARA_PROD_AVATAX_BASE.DBT_BASE.nexus as N
--             where
--                 N.JURISTYPEID = 'STA'
--                 and N.NEXUSTYPEID = 3
--                 and N.EFFDATE <= current_date
--                 and N.ENDDATE > current_date
--                 and state not in ('PA','MO'))

        and family_category <> 'Avatax'
        -- and nexustype <> 'MrsReturn'

    group by all

)
-- select segment_group, count(distinct sfdc_account_id)  from account_returns group by all; order by 2,6; where sfdc_account_id in ('0014000000Xf5JAAAZ') order by 1,6;

,Account_liability as (
    Select
    report_date,
    c.sfdc_account_id,
    avatax_accountid,
    c.account_name,
    c.SEGMENT_GROUP,
    dl_destaddr_region as Region,
    Return_Tier ,
    Avatax_tier,
    sst_customer_flag ,
    family_category,
    sum(tax_sum)* 4 as TOTAL_LIABILITY,
    -- sum(tax_sum)* 4 as liability,
    -- sum(case when tax_sum <> 0  then 1 else 0 end )   as Ava_tiers
    sum(av.cnt_document_id)*4   as AvaTax_Txns
    -- sum(case when tax_sum <> 0  then 1 else 0 end ) * 4  as Acc_Tier_utilised,

    from customer_data c
    join ANALYTICS_LOCAL_SAMUEL_LOZIER.GAI_AA_PROSPECT_TRANSFORM.lexman_ad_hoc_tax_by_account_state_l90___2025_12_05 av
        on c.sfdc_account_id = av.sfdc_account_id
    where 1=1
    --         and dl_destaddr_region in (
    --                 select distinct N.STATE
    --                 from AVALARA_PROD_AVATAX_BASE.DBT_BASE.nexus as N
    --                 where
    --                     N.JURISTYPEID = 'STA'
    --                     and N.NEXUSTYPEID = 3
    --                     and N.EFFDATE <= current_date
    --                     and N.ENDDATE > current_date
    --                     and n.state not in ('PA','MO'))
            and c.family_category = 'Avatax'
    group by all
    union
    select
    report_date,
    sfdc_account_id,
    avatax_accountid,
    account_name,
    SEGMENT_GROUP,
    region,
    Return_Tier ,
    Avatax_tier,
    sst_customer_flag ,
    family_category,
    TOTAL_LIABILITY,
    null as AvaTax_Txns
    from
    account_returns

)
-- Select count(distinct sfdc_account_id) as Total_Customers from account_liability group by all;
-- select SEGMENT_GROUP,count(distinct sfdc_account_id)  from Account_liability group by all ;where SFDC_ACCOUNT_ID in ('0010b00001rLW9uAAG');

,Zoominfo AS (
    SELECT
        report_date,
        ca.sfdc_account_id,
        ca.account_name,
        state,
        country,
        'Z' as Flag
    from
    customer_data  ca
    left join analytics_prod_prospect.prospect_mart.salesforce_firmographic sf on sf.salesforce_id = ca.sfdc_account_id
    left join ANALYTICS_PROD_PROSPECT.ZOOMINFO_MART.FACT_ZOOMINFO_COMPANY_LOCATION_ENRICH pz on pz.zoominfo_company_id = sf.zoom_company_id
    and lower(trim(pz.location_name)) = lower(trim(ca.account_name))
    where address_status in ('CURRENT','VALID')
    and UPPER(country) = 'UNITED STATES'
    and LOCATION_EMPLOYEE_COUNT >2
    and state is not null

    union

    select
    distinct
    ca.report_date,
    ca.sfdc_account_id,
    ca.account_name,
    -- ez.city,
    ez.state
    ,ez.country
    ,'EZ' as Flag
    from
    customer_data  ca
    left join analytics_prod_prospect.prospect_mart.salesforce_firmographic sf on sf.salesforce_id = ca.sfdc_account_id
    left  join ANALYTICS_PROD_INGEST.ZOOMINFO.CONTACT ez on ez.zoominfo_company_id = sf.zoom_company_id

    where 1=1
    and contact_accuracy_grade in ('A+')
    and UPPER(country) = 'UNITED STATES'
    and job_function not in ('Store Operations')
    -- and sfdc_account_id ='0015a00003DxPSMAA3'
    and state is not null


)
-- select * From zoominfo;

,Zoominfo_Locations as (
    Select distinct
    report_date,
    sfdc_account_id,
    account_name,
    state
    -- Flag,
    from Zoominfo
    -- where Flag ='EZ'

)
-- select * from Zoominfo_Locations;where sfdc_account_id ='0010b00001tNs4SAAS';

,zoominfo_data as (
    Select distinct
    report_date,
    sfdc_account_id,
    account_name,
    zl.state,
    -- n.jurisname,
    n.state as state_code

    from Zoominfo_Locations zl
    join  AVALARA_PROD_AVATAX_BASE.DBT_BASE.nexus n on upper(trim(zl.state)) = upper(trim(n.jurisname))
    where 1=1
--                 N.JURISTYPEID = 'STA'
--                 and N.NEXUSTYPEID = 3
--                 and N.EFFDATE <= current_date
--                 and N.ENDDATE > current_date
--                 and n.state not in ('PA','MO')

)
-- select * from zoominfo_data where sfdc_account_id ='0014000001XCPZNAA5';

,nexus_Change as (
    Select distinct
        a.sfdc_account_id,
        NEXUSCHANGEID,
        NEXUSID,
        NC.COMPANYID,
        ORIGSTATE,
        NEWSTATE,
        ORIGNEXUSTYPEID,
        NEWNEXUSTYPEID,
        CHANGEACTION,
        ORIGJURISTYPEID,
        NEWJURISTYPEID,
        NC.MODIFIEDUSERID,
        CHANGEDATE,
        row_number() over(partition by NC.COMPANYID, NEWSTATE, NEWJURISTYPEID order by CHANGEDATE asc) as EarliestRecord_Rank,
        row_number() over(partition by NC.COMPANYID, NEWSTATE, NEWJURISTYPEID order by CHANGEDATE desc) as LatestRecord_Rank,
    --     cast(CHANGEDATE as date) as Nexus_ChangeDate,
        cast(NEWEFFDATE as date) as NewEffDate,
        cast(NEWENDDATE as date) as NewEndDate
    from analytics_prod_mart.mart.dimaccount a
    left join AVALARA_PROD_AVATAX_BASE.DBT_BASE.COMPANY c on a.avatax_accountid = c.accountid
    left join AVALARA_PROD_AVATAX_BASE.DBT_BASE.NEXUSCHANGE NC on NC.COMPANYID = c.companyid
    where 1=1
        -- and sfdc_account_id = {{sfdc_account_id}}
        -- and COMPANYID in ('166931')
        and NEWJURISTYPEID in ('STA')
        -- and NEWSTATE in ('AR')
        and newcountry in ('US')
        and newstate not in ('NH','OR','MT','DE','VI')
    order by NC.CHANGEDATE asc

)
-- select * from nexus_Change;

,newly_add_nexus as (
    Select distinct
        sfdc_account_id,
        companyid,
        newstate as State_NewlyAdded_AsNexus,
        cast(changedate as date) as NewlyAdded_Date
    from nexus_Change
    where 1=1
        -- and EARLIESTRECORD_RANK = 1
    and LatestRecord_Rank =1
    order by newstate asc

)

,eco_nexus as (
    select distinct
    e1.companyid,
    e1.state,
    State_NewlyAdded_AsNexus,
    e1.maxsalesamountrunningtotal,
    e1.salesthreshold,
    cast(e1.thresholdcrosseddate as date) as  thresholdcrosseddate,
    cast(e1.thresholdcrosseddate_80percent as date) as thresholdcrosseddate_80percent,
    NewlyAdded_Date
    -- billingperiod,
    -- row_number() over(partition by companyid,state order by thresholdcrosseddate )
    from avalara_prod_econexus.econexus.econexusbaseagg e1
    left join newly_add_nexus n on n.companyid=e1.companyid and n.State_NewlyAdded_AsNexus =e1.state

    where 1=1
        and thresholdcrosseddate_80percent >= '2024-01-01'
        -- and thresholdcrosseddate >=>= '2024-01-01'
--         and e1.state in (
--             select distinct N.STATE
--             from AVALARA_PROD_AVATAX_BASE.DBT_BASE.nexus as N
--             where
--                 N.JURISTYPEID = 'STA'
--                 and N.NEXUSTYPEID = 3
--                 and N.EFFDATE <= current_date
--                 and N.ENDDATE > current_date
--                 and n.state not in ('PA','MO'))

)
-- select * from eco_nexus;

,econex_volunteer as (
    select
    ar.Report_date,
    ar.sfdc_account_id,
    ar.Account_name,
    ar.Segment_group,
    -- ar.nexustype,
    ar.region,
    en.state as Volunteer,
    en.State_NewlyAdded_AsNexus ,
    thresholdcrosseddate,
    thresholdcrosseddate_80percent,
    NewlyAdded_Date,
    from Account_liability ar
    left join AVALARA_PROD_AVATAX_BASE.DBT_BASE.COMPANY c on ar.avatax_accountid = c.accountid
    left join eco_nexus en on en.companyid = c.companyid and en.state = ar.region
    where state is not null
    -- and en.companyid ='6284755'

)
-- select Segment_group,count(distinct sfdc_account_id)as counts  from econex_volunteer group by all;

,zoominfo_sst_data as (
    select
    ar.Report_date,
    ar.sfdc_account_id,
    ar.Account_name,
    ar.Segment_group,
    -- ar.nexustype,
    ar.region,
    zd.state_code as Non_Volunteer,
    count(state_code) over(partition by ar.sfdc_account_id) as state_code,
    case when count(state_code) over(partition by ar.sfdc_account_id)> 0 and zd.state_code is null then ar.region else null end as Volunteer
    from Account_liability ar
    -- Account_liability ar
    left join zoominfo_data zd on ar.sfdc_account_id = zd.sfdc_account_id and ar.region = zd.state_code

)
-- select Segment_group,count(distinct sfdc_account_id) as counts from zoominfo_sst_data group by all; where sfdc_account_id in ('00130000002qsfhAAA',

-- '0010b00002MJcJYAA1',
-- '0015a00002noERlAAM',
-- '0015a00002rKclpAAC',
-- '001Uz00000OhjYnIAJ',
-- '0014000000h8IXoAAM') ;

,zoominfo_non_vol as (
    select distinct
    report_date,
    sfdc_account_id,
    account_name,
    Non_Volunteer
    from zoominfo_sst_data
    where Non_Volunteer is not null

)

,zoominfo_vol AS (
    select distinct
    report_date,
    sfdc_account_id,
    account_name,
    Volunteer
    from zoominfo_sst_data
    where Volunteer is not null

)
-- select * from zoominfo_vol;
,avatax_docs as (
    select
    c.sfdc_account_id,
    avatax_account_id,
    dl_destaddr_region,
    family_category,
    -- sum(tax_sum)* 4 as liability,
    -- sum(case when tax_sum <> 0  then 1 else 0 end )   as Ava_tiers
    sum(tax_sum)* 4 as liability,
    -- sum(case when tax_sum <> 0  then 1 else 0 end )   as Ava_tiers
    sum(cnt_document_id)*4   as AvaTax_Txns


    from customer_data c join
    ANALYTICS_LOCAL_SAMUEL_LOZIER.GAI_AA_PROSPECT_TRANSFORM.lexman_ad_hoc_tax_by_account_state_l90___2025_12_05 av
    on c.sfdc_account_id = av.sfdc_account_id
    -- where 1=1
    -- and dl_destaddr_region in (
    --         select distinct N.STATE
    --         from AVALARA_PROD_AVATAX_BASE.DBT_BASE.nexus as N
    --         where
    --             N.JURISTYPEID = 'STA'
    --             and N.NEXUSTYPEID = 3
    --             and N.EFFDATE <= current_date
    --             and N.ENDDATE > current_date
    --             and n.state not in ('PA','MO'))
    -- and c.family_category = 'Avatax'
    group by all

)
-- select *
-- from avatax_docs
-- where sfdc_account_id ='0010b00001rLW9uAAG';

,Location_level_flag as (
    select distinct
        ar.sfdc_account_id,
        ar.account_name,
        ar.segment_group,
        -- al.nexustype,---if returns are filed for same state with different nexustype showuld we consider both of them ?
        ar.region,

        -- znv.Non_Volunteer,
        -- zv.Volunteer,

        case when znv.Non_Volunteer is not null then 'Non_Volunteer'
            when zv.Volunteer is not null
                and ar.Region in (
                    select distinct N.STATE
                    from AVALARA_PROD_AVATAX_BASE.DBT_BASE.nexus as N
                    where
                        N.JURISTYPEID = 'STA'
                        and N.NEXUSTYPEID = 3
                        and N.EFFDATE <= current_date
                        and N.ENDDATE > current_date
                        and n.state not in ('PA','MO'))
                then 'Volunteer'
            when zv.Volunteer is not null then 'Non SST State' end as zoominfo_flag,

    --     ev.volunteer,

        case when ev.volunteer is not null
                and ar.Region in (
                        select distinct N.STATE
                        from AVALARA_PROD_AVATAX_BASE.DBT_BASE.nexus as N
                        where
                            N.JURISTYPEID = 'STA'
                            and N.NEXUSTYPEID = 3
                            and N.EFFDATE <= current_date
                            and N.ENDDATE > current_date
                            and n.state not in ('PA','MO'))
                then 'Volunteer'
            when ev.Volunteer is not null then 'Non SST State'
            end as econex_Volunteer,

        case when  econex_Volunteer is not null then econex_Volunteer
        when zoominfo_flag is not null and  econex_Volunteer is null then zoominfo_flag else null
        end as State_Flag,

        ar.TOTAL_LIABILITY,
    --     case when econex_Volunteer is not null then '0.05'
    --     when zv.Volunteer is not null and econex_Volunteer is null then '0.05'
    --     else 0 end as CSP_FEE_Percent,

        case when State_Flag in ('Volunteer') then '0.05'
        else 0 end as CSP_FEE_Percent,

    --     case when  econex_Volunteer is not null then round(8/12,2)
    --     when zv.Volunteer is not null and econex_Volunteer is null then round(8/12,2) else 0 end  as Time_to_go_Live_SST,

        case when State_Flag in ('Volunteer') then round(8/12,2) else 0 end  as Time_to_go_Live_SST,

    --     case when econex_Volunteer is not null  then round(ar.TOTAL_LIABILITY*0.05*0.67,2)
    --     when zv.Volunteer is not null and econex_Volunteer is null  then round(ar.TOTAL_LIABILITY*0.05*0.67,2)
    --     else 0 end Potential_SST_Revenue, ------can a customer file under sst volenteer and non volunteer with core returns prodcut wiht out SST?

        case when State_Flag in ('Volunteer') then round(ar.TOTAL_LIABILITY*0.05*0.67,2)
        else 0 end Potential_SST_Revenue, ------can a customer file under sst volenteer and non volunteer with core returns prodcut wiht out SST?

        coalesce(al.COUNT_RETURNS,0) as Estimated_forms_lost,
        coalesce(al.non_zero_returns,0) as Non_Zero_Estimated_forms_lost,
        coalesce(ar.Return_Tier,0) as Return_Tier_Plan,



        case when Return_Tier_Plan between 1 and 15 then 73
        when Return_Tier_Plan between 15 and 51 then 69
        when Return_Tier_Plan between 51 and 101 then 65
        when Return_Tier_Plan between 101 and 251 then 62
        when Return_Tier_Plan between 251 and 501 then 60
        when Return_Tier_Plan between 501 and 751 then 57
        when Return_Tier_Plan between 751 and 1001 then 55
        when Return_Tier_Plan > 1000 then 53 else 0
        end Price_per_return,

        round(Non_Zero_Estimated_forms_lost*Price_per_return,2) as Return_ARR_Lost,
        ar.Avatax_tier,
        coalesce(av.AvaTax_Txns,0)as AvaTax_Txns_Used,

        -- sum(ar.AvaTax_Txns) over(partition by ar.sfdc_account_id) as Account_Level_AvaTax_Txns_Used,
        -- coalesce(ar.Account_Level_AvaTax_Txns,0) as Account_Level_AvaTax_Txns_Used,

        ar.sst_customer_flag ,
        ar.family_category

    from Account_liability ar
    left join account_returns al on al.sfdc_account_id = ar.sfdc_account_id and al.region = ar.region
    left join zoominfo_non_vol  znv on ar.sfdc_account_id = znv.sfdc_account_id and ar.region = znv.Non_Volunteer
    left join zoominfo_vol zv on ar.sfdc_account_id = zv.sfdc_account_id and ar.region = zv.Volunteer
    left join econex_volunteer ev on ev.sfdc_account_id = ar.sfdc_account_id and ar.region = ev.Volunteer
    left join avatax_docs av on ar.sfdc_account_id = av.sfdc_account_id and ar.region = av.dl_destaddr_region
    where 1=1

)
-- select * from Location_level_flag ;where sfdc_account_id ='0010b00002YKTcrAAH'; ----Customer & Regionl level

,good_fit_sst as (
    Select distinct
        sfdc_account_id,
        account_name,
        segment_group,
        sst_customer_flag ,
        family_category,
        -- sst_customer_flag,
        -- nexustype,
        -- zoominfo_flag,
        -- zoominfo_Volunteer,
        -- econex_Volunteer,
        State_Flag,
        count(distinct Region) as COUNT_States,
        sum(TOTAL_LIABILITY) as Total_Liability,
        CSP_FEE_Percent,
        Time_to_go_Live_SST,
        sum(Potential_SST_Revenue) as Potential_ARR,
        sum(Estimated_forms_lost) as Estimated_Return_Lost,
        sum(Non_Zero_Estimated_forms_lost) as Non_Zero_Estimated_forms_lost,
        Return_Tier_Plan,
        Price_per_return,
        sum(Return_ARR_Lost) as RETURN_ARR_LOST,
        (sum(Potential_SST_Revenue)-sum(Return_ARR_Lost)) as ARR_GAIN_onlyReturns,
        Avatax_tier,
        CASE
        WHEN Avatax_tier BETWEEN 250 AND 499 THEN 469.581
        WHEN Avatax_tier BETWEEN 500 AND 999 THEN 940.443
        WHEN Avatax_tier BETWEEN 1000 AND 1499 THEN 1567.839
        WHEN Avatax_tier BETWEEN 1500 AND 1999 THEN 2117.619
        WHEN Avatax_tier BETWEEN 2000 AND 2499 THEN 2588.4915
        WHEN Avatax_tier BETWEEN 2500 AND 3499 THEN 3058.0725
        WHEN Avatax_tier BETWEEN 3500 AND 4999 THEN 3607.8525
        WHEN Avatax_tier BETWEEN 5000 AND 7499 THEN 4391.772
        WHEN Avatax_tier BETWEEN 7500 AND 9999 THEN 5568.948
        WHEN Avatax_tier BETWEEN 10000 AND 14999 THEN 7059.171
        WHEN Avatax_tier BETWEEN 15000 AND 19999 THEN 8863.743
        WHEN Avatax_tier BETWEEN 20000 AND 29999 THEN 11216.8035
        WHEN Avatax_tier BETWEEN 30000 AND 39999 THEN 14040.7365
        WHEN Avatax_tier BETWEEN 40000 AND 49999 THEN 16393.797
        WHEN Avatax_tier BETWEEN 50000 AND 74999 THEN 18667.9395
        WHEN Avatax_tier BETWEEN 75000 AND 99999 THEN 22669.0485
        WHEN Avatax_tier BETWEEN 100000 AND 124999 THEN 27139.728
        WHEN Avatax_tier BETWEEN 125000 AND 149999 THEN 30669.9645
        WHEN Avatax_tier BETWEEN 150000 AND 199999 THEN 34121.283
        WHEN Avatax_tier BETWEEN 200000 AND 249999 THEN 38514.357
        WHEN Avatax_tier BETWEEN 250000 AND 299999 THEN 42749.595
        WHEN Avatax_tier BETWEEN 300000 AND 399999 THEN 46671.7965
        WHEN Avatax_tier BETWEEN 400000 AND 499999 THEN 55143.585
        WHEN Avatax_tier BETWEEN 500000 AND 749999 THEN 63379.932
        WHEN Avatax_tier BETWEEN 750000 AND 999999 THEN 74909.793
        WHEN Avatax_tier BETWEEN 1000000 AND 1499999 THEN 89813.3565
        WHEN Avatax_tier BETWEEN 1500000 AND 1999999 THEN 103933.0005
        WHEN Avatax_tier BETWEEN 2000000 AND 2999999 THEN 121033.101
        WHEN Avatax_tier BETWEEN 3000000 AND 4999999 THEN 147075.852
        WHEN Avatax_tier BETWEEN 5000000 AND 6999999 THEN 197669.8395
        WHEN Avatax_tier BETWEEN 7000000 AND 9999999 THEN 210886.557
        WHEN Avatax_tier BETWEEN 10000000 AND 12999999 THEN 248668.728
        WHEN Avatax_tier BETWEEN 13000000 AND 16999999 THEN 270672.864
        WHEN Avatax_tier BETWEEN 17000000 AND 22999999 THEN 301050.477
        WHEN Avatax_tier BETWEEN 23000000 AND 29999999 THEN 352239.5205
        WHEN Avatax_tier BETWEEN 30000000 AND 38999999 THEN 404196.9645
        WHEN Avatax_tier BETWEEN 39000000 AND 50999999 THEN 470209.3725
        WHEN Avatax_tier BETWEEN 51000000 AND 66999999 THEN 559316.415
        WHEN Avatax_tier BETWEEN 67000000 AND 87999999 THEN 678626.445
        WHEN Avatax_tier BETWEEN 88000000 AND 114999999 THEN 834590.6205
        WHEN Avatax_tier BETWEEN 115000000 AND 149999999 THEN 1033618.74
        WHEN Avatax_tier BETWEEN 150000000 AND 194999999 THEN 1290970.107
        WHEN Avatax_tier BETWEEN 195000000 AND 253999999 THEN 1621032.147
        WHEN Avatax_tier BETWEEN 254000000 AND 330999999 THEN 2111498.298
        WHEN Avatax_tier BETWEEN 331000000 AND 430999999 THEN 2751598.164
        WHEN Avatax_tier BETWEEN 431000000 AND 560999999 THEN 3582896.709
        WHEN Avatax_tier >= 561000000 THEN 4663584.807
        ELSE 0
        END AS Avatax_tier_price,

        coalesce(sum(AvaTax_Txns_Used),0) as Txns_utilied,
        sum(sum(AvaTax_Txns_Used)) over(partition by sfdc_account_id) as Account_Level_Txns_utilied,
        -- coalesce(sum(Account_Level_AvaTax_Txns_Used),0) as Account_Level_Txns_utilied,

        round(case when state_flag = 'Volunteer' then (Account_Level_Txns_utilied-coalesce(sum(AvaTax_Txns_Used),0))/0.7 else null end,0) as Est_AvaTax_Txns_AfterSST,  -- Assuming an average AvaTax customer utilises 70% of their Txns

        CASE when Est_AvaTax_Txns_AfterSST >= Avatax_Tier then Avatax_tier_price else ( -- if the txn count estimate from interim docs table gives weird result, then not considering the scenario
        case WHEN Est_AvaTax_Txns_AfterSST BETWEEN 250 AND 499 THEN 469.581
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 500 AND 999 THEN 940.443
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 1000 AND 1499 THEN 1567.839
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 1500 AND 1999 THEN 2117.619
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 2000 AND 2499 THEN 2588.4915
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 2500 AND 3499 THEN 3058.0725
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 3500 AND 4999 THEN 3607.8525
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 5000 AND 7499 THEN 4391.772
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 7500 AND 9999 THEN 5568.948
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 10000 AND 14999 THEN 7059.171
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 15000 AND 19999 THEN 8863.743
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 20000 AND 29999 THEN 11216.8035
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 30000 AND 39999 THEN 14040.7365
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 40000 AND 49999 THEN 16393.797
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 50000 AND 74999 THEN 18667.9395
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 75000 AND 99999 THEN 22669.0485
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 100000 AND 124999 THEN 27139.728
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 125000 AND 149999 THEN 30669.9645
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 150000 AND 199999 THEN 34121.283
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 200000 AND 249999 THEN 38514.357
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 250000 AND 299999 THEN 42749.595
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 300000 AND 399999 THEN 46671.7965
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 400000 AND 499999 THEN 55143.585
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 500000 AND 749999 THEN 63379.932
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 750000 AND 999999 THEN 74909.793
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 1000000 AND 1499999 THEN 89813.3565
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 1500000 AND 1999999 THEN 103933.0005
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 2000000 AND 2999999 THEN 121033.101
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 3000000 AND 4999999 THEN 147075.852
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 5000000 AND 6999999 THEN 197669.8395
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 7000000 AND 9999999 THEN 210886.557
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 10000000 AND 12999999 THEN 248668.728
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 13000000 AND 16999999 THEN 270672.864
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 17000000 AND 22999999 THEN 301050.477
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 23000000 AND 29999999 THEN 352239.5205
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 30000000 AND 38999999 THEN 404196.9645
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 39000000 AND 50999999 THEN 470209.3725
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 51000000 AND 66999999 THEN 559316.415
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 67000000 AND 87999999 THEN 678626.445
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 88000000 AND 114999999 THEN 834590.6205
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 115000000 AND 149999999 THEN 1033618.74
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 150000000 AND 194999999 THEN 1290970.107
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 195000000 AND 253999999 THEN 1621032.147
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 254000000 AND 330999999 THEN 2111498.298
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 331000000 AND 430999999 THEN 2751598.164
            WHEN Est_AvaTax_Txns_AfterSST BETWEEN 431000000 AND 560999999 THEN 3582896.709
            WHEN Est_AvaTax_Txns_AfterSST >= 561000000 THEN 4663584.807
            ELSE Avatax_tier_price end)
        END AS Est_AvaTax_Price_AfterSST,

    --     case when Est_AvaTax_Txns_AfterSST = 0 then 0
    --          else (Est_AvaTax_Price_AfterSST-Avatax_tier_price) end as Avatax_Lost_ARR,

        case when Avatax_Tier is not null then Avatax_tier_price-Est_AvaTax_Price_AfterSST 
            when family_category = 'Avatax' then 0
            else 0 end as Avatax_Lost_ARR,
        -- Est_AvaTax_Price_AfterSST-Avatax_tier_price as Avatax_Lost_ARR,

        ARR_GAIN_onlyReturns-Avatax_Lost_ARR as Overall_ARR_Gain,

    --     case when Overall_ARR_Gain > 0 then 'Good Fit For SST'  else 'Not a Good Fit For SST' end as Customer_SST_Flag

        case when Overall_ARR_Gain > 0 and State_Flag in ('Volunteer') then 'VOLUNTEER SST STATE - Good Fit For SST'
            when Overall_ARR_Gain <= 0 and State_Flag in ('Volunteer') then 'VOLUNTEER SST STATE - Not a Good Fit For SST'
            when State_Flag in ('Non_Volunteer') then 'NON VOLUNTEER SST STATE'
            when State_Flag is null then 'No Data Captured'
            else State_Flag end as Customer_SST_State_Fit_Flag,


    from Location_level_flag lf

    where 1=1
    group by all

)

-- Select * from good_fit_sst; -- Customer State Flag level output


,customer_sst_output_category AS (
    SELECT
        sfdc_account_id,
        account_name,
        segment_group,
        sst_customer_flag,
        family_category,
        -- Assign priority to each flag type
        Customer_SST_State_Fit_Flag,
        CASE Customer_SST_State_Fit_Flag
            WHEN 'VOLUNTEER SST STATE - Good Fit For SST' THEN 1
            WHEN 'VOLUNTEER SST STATE - Not a Good Fit For SST' THEN 2
            WHEN 'NON VOLUNTEER SST STATE' THEN 3
            WHEN 'Non SST State' THEN 4
            WHEN 'No Data Captured' THEN 5
            ELSE 6  -- Other State_Flag values
        END AS priority,
        ROW_NUMBER() OVER (
            PARTITION BY sfdc_account_id 
            ORDER BY 
                CASE Customer_SST_State_Fit_Flag
                    WHEN 'VOLUNTEER SST STATE - Good Fit For SST' THEN 1
                    WHEN 'VOLUNTEER SST STATE - Not a Good Fit For SST' THEN 2
                    WHEN 'NON VOLUNTEER SST STATE' THEN 3
                    WHEN 'Non SST State' THEN 4
                    WHEN 'No Data Captured' THEN 5
                    ELSE 6
                END
        ) AS rn
    FROM good_fit_sst
    qualify rn = 1
)

 ---------- Customer level output

Select
    -- *
    Family_category,
    SST_Customer_Flag,
    segment_group,
    Customer_SST_State_Fit_Flag,
    -- Customer_SST_State_Fit_Flag,
    count(distinct sfdc_account_id),
from customer_sst_output_category
where 1=1
    -- and SST_Customer_Flag = 'Non_SST_Customer'
    -- and Customer_SST_State_Fit_Flag in ('VOLUNTEER SST STATE - Good Fit For SST')
    -- and sfdc_account_id in ('0015a000039lQDvAAM')    -- and family_category = 'Avatax'
group by all
;
