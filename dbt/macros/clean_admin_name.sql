{#
  Nettoie un nom de division administrative UCDP :
  - espaces en trop et chaînes vides -> NULL
  - retire le suffixe anglais « province » ou « territory » (ex. « Nord-Kivu province » -> « Nord-Kivu »)
  Fonctionne sur BigQuery et DuckDB (même syntaxe regexp_replace, moteur RE2).
#}
{% macro clean_admin_name(column_name) -%}
    nullif(
        trim(regexp_replace(trim(cast({{ column_name }} as {{ dbt.type_string() }})), '(?i) +(province|territory)$', '')),
        ''
    )
{%- endmacro %}
