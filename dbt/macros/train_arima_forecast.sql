{#
  Bonus BigQuery ML : prévision des victimes civiles mensuelles par province (ARIMA_PLUS).

  Lancement (après dbt build) :
      dbt run-operation train_arima_forecast
  ou avec un autre horizon :
      dbt run-operation train_arima_forecast --args '{horizon: 6}'

  Ce que fait la macro :
    1. entraîne (ou ré-entraîne) le modèle marts.arima_civilian_deaths_province,
       une série temporelle par province (time_series_id_col) ;
    2. écrit marts.mart_forecast_civilian_deaths : 36 derniers mois réels + 6 mois prévus,
       avec l'intervalle de confiance à 90 %, prêt pour le dashboard.
#}

{% macro train_arima_forecast(horizon=none) %}

    {% if target.type != 'bigquery' %}
        {{ exceptions.raise_compiler_error("train_arima_forecast ne fonctionne que sur BigQuery (BigQuery ML).") }}
    {% endif %}

    {% set horizon = horizon or var('ml_horizon_months') %}
    {% set training = ref('ml_monthly_civilian_deaths') %}
    {% set model_name = '`' ~ target.database ~ '.' ~ training.schema ~ '.arima_civilian_deaths_province`' %}
    {% set forecast_table = '`' ~ target.database ~ '.' ~ training.schema ~ '.mart_forecast_civilian_deaths`' %}

    {% set create_model %}
        create or replace model {{ model_name }}
        options (
            model_type = 'ARIMA_PLUS',
            time_series_timestamp_col = 'mois',
            time_series_data_col = 'victimes_civiles',
            time_series_id_col = 'province',
            data_frequency = 'MONTHLY',
            horizon = {{ horizon }},
            auto_arima = true,
            clean_spikes_and_dips = true   -- atténue l'effet des massacres exceptionnels sur la tendance
        ) as
        select mois, province, victimes_civiles
        from {{ training }}
    {% endset %}

    {% set create_forecast %}
        create or replace table {{ forecast_table }} as
        with history as (
            select
                mois,
                province,
                'réel' as type_valeur,
                cast(victimes_civiles as float64) as victimes_civiles,
                cast(null as float64) as borne_basse_90,
                cast(null as float64) as borne_haute_90
            from {{ training }}
            where mois > date_sub((select max(mois) from {{ training }}), interval 36 month)
        ),
        forecast as (
            select
                cast(forecast_timestamp as date) as mois,
                province,
                'prévision' as type_valeur,
                -- un nombre de victimes ne peut pas être négatif
                greatest(forecast_value, 0) as victimes_civiles,
                greatest(prediction_interval_lower_bound, 0) as borne_basse_90,
                prediction_interval_upper_bound as borne_haute_90
            from ml.forecast(
                model {{ model_name }},
                struct({{ horizon }} as horizon, 0.9 as confidence_level)
            )
        )
        select * from history
        union all
        select * from forecast
    {% endset %}

    {{ log("Entraînement du modèle ARIMA_PLUS " ~ model_name ~ " ...", info=true) }}
    {% do run_query(create_model) %}
    {{ log("Écriture des prévisions dans " ~ forecast_table ~ " ...", info=true) }}
    {% do run_query(create_forecast) %}
    {{ log("Terminé : prévision sur " ~ horizon ~ " mois.", info=true) }}

{% endmacro %}
