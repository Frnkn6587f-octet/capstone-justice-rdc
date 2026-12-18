{#
  Par défaut, dbt écrirait dans « staging_marts » (dataset du profil + suffixe).
  Ici on veut écrire exactement dans les datasets créés par Terraform : staging et marts.
  Donc : si un modèle a un +schema, on utilise ce nom tel quel ; sinon le dataset du profil.
#}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema }}
    {%- else -%}
        {{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}
