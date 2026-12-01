# Cube SSAS — rangé (hors TP1 / TP2 / TP3)

Ce dossier contient le travail du cube `Olist Sales` (Analysis Services
Multidimensionnel). Il **n'est pas demandé** par les trois TP : le code est conservé,
non utilisé.

## Ce qu'il contient

| Fichier | Contenu |
|---|---|
| `ssas_install_config.ini` | configuration d'une installation silencieuse de SSAS (SQL Server 2022 Developer) |
| `mdx/calculated_members.mdx` | membres calculés (taux de retard, panier moyen, part de chaque type de paiement…) |
| `mdx/business_questions.mdx` | requêtes MDX répondant aux questions métier |

Les scripts SQL associés sont dans `archive/` (`05_ssas_service_access.sql`,
`05a_check_ssas_instance.sql`).

## Ce que le cube consommerait

Il lit les tables de `marts`, c'est-à-dire **exactement** ce que produit le TP3 :

| Table | Lignes | Rôle |
|---|---|---|
| `marts.fact_sales` | 112 650 | faits des ventes |
| `marts.fact_payments` | 103 886 | faits des paiements |
| `marts.fact_orders` | 99 441 | faits des commandes (4 clés de date) |
| `marts.dim_date` | 1 462 | Date : année → trimestre → mois → jour |
| `marts.dim_customers` | 99 441 | Client |
| `marts.dim_customer` | 96 097 | Client au grain **personne** |
| `marts.dim_products` | 32 951 | Produit (catégorie traduite) |
| `marts.dim_sellers` | 3 095 | Vendeur |
| `marts.dim_geography` | 19 016 | Géographie (préfixe postal) |
| `marts.dim_payment_type` | 6 | Type de paiement |
| `marts.dim_order_status` | 9 | Statut de commande |

Le modèle dimensionnel est donc **prêt** : seul le cube manque.

## Installation (si un jour nécessaire)

1. `SQL2022-SSEI-Dev.exe /ACTION=Download /MEDIATYPE=ISO /MEDIAPATH="C:\dev\sql2022"`
2. monter l'ISO, puis
   `setup.exe /ConfigurationFile="<...>\cube\ssas_install_config.ini" /IACCEPTSQLSERVERLICENSETERMS /QUIET`
3. vérifier `Summary.txt` (`Final result: Passed`) puis le service `MSSQLServerOLAPService` (port 2383)
4. droits sur `marts` : `archive/05_ssas_service_access.sql`
5. Visual Studio 2022 + extension *Analysis Services Projects*
