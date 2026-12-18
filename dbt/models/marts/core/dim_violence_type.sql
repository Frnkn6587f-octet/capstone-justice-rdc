-- dim_violence_type : une ligne = un type de violence (3 lignes), à partir du seed.
select
    {{ dbt_utils.generate_surrogate_key(['type_of_violence']) }} as violence_type_key,
    type_of_violence,
    libelle_court,
    libelle,
    description
from {{ ref('violence_types') }}
