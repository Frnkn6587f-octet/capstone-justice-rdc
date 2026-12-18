-- À lancer dans la console BigQuery après « dbt run-operation train_arima_forecast ».
-- Montre, pour chaque province, le modèle ARIMA choisi automatiquement et sa qualité (AIC, saisonnalité).
select *
from ml.arima_evaluate(model `{{ target.database }}.marts.arima_civilian_deaths_province`);
