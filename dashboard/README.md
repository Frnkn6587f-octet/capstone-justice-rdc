# Dashboard Looker Studio : plan et construction pas à pas

Le dashboard se construit **à la main** dans Looker Studio (https://lookerstudio.google.com), branché sur les tables
`marts` créées par dbt. Rien à installer. Compter environ 1 h 30 la première fois.

Lien public du dashboard : **`<à coller ici une fois publié>`**

## 1. Ce que montre le dashboard (une page)

```
┌──────────────────────────────────────────────────────────────────────────────┐
│ Violences contre les civils en RDC (UCDP GED 26.1)   [Période] [Province] [Type] │
├───────────────┬───────────────┬───────────────┬──────────────────────────────┤
│ Victimes      │ Part des      │ Taux          │ Nombre d'événements          │
│ civiles       │ violences     │ d'incertitude │                              │
│ (total)       │ unilatérales  │               │                              │
├───────────────┴───────────────┴───────┬───────┴──────────────────────────────┤
│ Victimes civiles par mois (courbe)    │ Victimes civiles par province        │
│                                       │ (barres)                             │
├───────────────────────────────────────┼──────────────────────────────────────┤
│ Carte à bulles des territoires        │ Top 10 des acteurs les plus          │
│ (taille = victimes civiles 12 mois,   │ meurtriers (violence unilatérale)    │
│  couleur = zone récurrente)           │                                      │
├───────────────────────────────────────┴──────────────────────────────────────┤
│ Territoires à prioriser (tableau : rang, territoire, mois actifs sur 12, ...)  │
│ Constats (3 à 5 phrases chiffrées)                                             │
└──────────────────────────────────────────────────────────────────────────────┘
```

| Tuile | Source (dataset `marts`) | Exigence du guide |
|---|---|---|
| 4 indicateurs chiffrés (scorecards) | `mart_monthly_province` | KPIs |
| Courbe mensuelle | `mart_monthly_province` | tuile **temporelle** |
| Barres par province | `mart_monthly_province` | tuile **catégorielle** |
| Top 10 des acteurs | `mart_actor_ranking` | tuile catégorielle |
| Carte à bulles | `mart_territory_recurrence` | carte |
| Tableau des territoires | `mart_territory_recurrence` | priorisation |
| Filtres : période, province, type | contrôles | **filtres interactifs** |

## 2. Construction, clic par clic

### Étape A. Créer le rapport et la première source
1. Ouvrir https://lookerstudio.google.com avec le compte Google qui a accès au projet.
2. **Créer** → **Rapport**. Dans « Ajouter des données au rapport », choisir **BigQuery**.
3. Autoriser l'accès si demandé, puis : **Mes projets** → votre projet → dataset `marts` → table `mart_monthly_province` → **Ajouter**.
4. Renommer le rapport (en haut à gauche) : « Violences contre les civils en RDC ».

### Étape B. Ajouter les deux autres sources
Menu **Ressource** → **Gérer les sources de données ajoutées** → **Ajouter une source de données** → BigQuery →
`marts.mart_actor_ranking`, puis recommencer pour `marts.mart_territory_recurrence`.

### Étape C. Champs calculés (une fois par source)
Menu **Ressource** → **Gérer les sources de données ajoutées** → **Modifier** sur la source → **Ajouter un champ**.

Dans `mart_monthly_province` :

| Nom du champ | Formule | Type |
|---|---|---|
| `Part violences unilatérales` | `SUM(nb_evenements_unilateraux) / SUM(nb_evenements)` | Nombre → Pourcentage |
| `Taux d'incertitude` | `SUM(nb_evenements_incertains) / SUM(nb_evenements)` | Nombre → Pourcentage |

On divise des **sommes**, pas une moyenne de pourcentages : le résultat reste juste quand on filtre.

Dans `mart_territory_recurrence` :

| Nom du champ | Formule | Type |
|---|---|---|
| `Position` | `CONCAT(latitude, ",", longitude)` | Géo → **Latitude, longitude** |
| `Zone récurrente` | `IF(est_zone_recurrente, "Récurrente (≥ 6 mois sur 12)", "Occasionnelle")` | Texte |

Dans chaque source, vérifier que `mois` est de type **Date** (et pas Texte).

### Étape D. Les 4 indicateurs chiffrés (en haut)
**Insérer** → **Fiche d'évaluation** (Scorecard), 4 fois. Source `mart_monthly_province` :
1. Métrique `victimes_civiles` (agrégation Somme), titre « Victimes civiles ».
2. Métrique `Part violences unilatérales`.
3. Métrique `Taux d'incertitude`.
4. Métrique `nb_evenements` (Somme), titre « Événements ».

### Étape E. Tuile temporelle : victimes civiles par mois
**Insérer** → **Graphique de séries temporelles**. Source `mart_monthly_province`.
Dimension : `mois` (granularité Année-mois). Métrique : `victimes_civiles` (Somme).
Option utile : Style → cocher « Afficher les points » ; ajouter une 2e métrique `victimes_total_best` en pointillé si vous voulez comparer.

### Étape F. Tuile catégorielle : victimes par province
**Insérer** → **Graphique à barres**. Source `mart_monthly_province`. Dimension : `province`. Métrique : `victimes_civiles`.
Tri : `victimes_civiles` décroissant. Nombre de barres : 10.

### Étape G. Top 10 des acteurs (violence unilatérale)
**Insérer** → **Graphique à barres** (horizontal). Source `mart_actor_ranking`. Dimension : `acteur`. Métrique : `victimes_civiles`.
Filtre du graphique : **Ajouter un filtre** → Inclure `type_of_violence` **Égal à** `3`. Tri décroissant, 10 barres.
Titre : « Acteurs responsables du plus de victimes civiles (violence unilatérale) ».

### Étape H. Carte à bulles
**Insérer** → **Google Maps** → **Carte à bulles**. Source `mart_territory_recurrence`.
Emplacement : `Position`. Info-bulle : `territoire`. Taille : `victimes_civiles_12m`. Couleur : `Zone récurrente`.
Centrer la carte sur l'Est de la RDC (zoom manuel), puis Style → « Activer le zoom » au choix.

### Étape I. Tableau des territoires à prioriser
**Insérer** → **Tableau**. Source `mart_territory_recurrence`.
Dimensions : `rang_priorite`, `province`, `territoire`. Métriques : `nb_mois_actifs_12m`, `taux_recurrence_12m_pct`,
`victimes_civiles_12m`, `nb_evenements_12m`. Tri : `rang_priorite` croissant. 15 lignes par page.

### Étape J. Filtres
**Ajouter une commande** :
1. **Sélecteur de période** : il agit sur les graphiques qui ont un champ Date (`mois`). Période par défaut : « Personnalisée » 2015-01-01 → fin des données.
2. **Liste déroulante** : champ de contrôle `province` (source `mart_monthly_province`).
3. **Liste déroulante** : champ `type_violence` (libellé du type).

Looker Studio applique un filtre aux graphiques des autres sources quand elles ont un champ **du même nom** (`province`, `mois`).
Vérifiez-le en choisissant « Ituri » : la courbe, les barres et le top des acteurs doivent changer.
Si un graphique ne réagit pas, sélectionnez-le et regardez sa source ; au besoin, faites-en une copie sur la bonne source.

### Étape K. Textes
**Insérer** → **Zone de texte** :
- Sous le titre : « Source : UCDP GED 26.1 (Uppsala Conflict Data Program). Événements mortels de violence organisée seulement. »
- En bas : les 3 à 5 constats chiffrés (voir `insights_queries.sql` pour obtenir les chiffres).

## 3. Rendre le dashboard public
1. Pour chaque source (Ressource → Gérer les sources) : **Identifiants des données** = **Propriétaire** (le lecteur n'a pas besoin d'accès BigQuery).
2. Bouton **Partager** → **Accès général** → « Toute personne disposant du lien » → **Lecteur**.
3. Copier le lien, l'ouvrir dans une **fenêtre de navigation privée** : le dashboard doit s'afficher sans connexion.
4. Coller le lien en haut de ce fichier et dans le `README.md`.

## 4. Constats (à écrire avec les vrais chiffres)

Lancez les requêtes de `insights_queries.sql` dans la console BigQuery, puis rédigez 3 à 5 phrases du type :
« Entre <année> et <année>, <province> concentre <x> % des victimes civiles de l'Est. »
N'écrivez que des chiffres lus dans vos tables. Ne recopiez aucun chiffre d'un autre rapport sans le citer.
