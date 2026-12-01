# Cube SSAS — rangé (hors TP1 / TP2 / TP3)

Ce dossier contient le travail du **cube `Olist Sales`** (Analysis Services
Multidimensionnel) : il **n'est pas demandé** par les trois TP traités dans ce dépôt.

| Fichier | Contenu |
|---|---|
| `ssas_install_config.ini` | configuration d'une installation silencieuse de SSAS (SQL Server 2022 Developer) |
| `mdx/calculated_members.mdx` | les membres calculés (taux de retard, panier moyen, part de chaque type de paiement…) |
| `mdx/business_questions.mdx` | les requêtes MDX qui répondent aux questions métier |

## Pourquoi il est là

Le cube consomme les tables de `marts`, c'est-à-dire **exactement** ce que produit le TP3 :

| Table | Lignes | Utilisée comme |
|---|---|---|
| `marts.fact_sales` | 112 650 | table de faits des ventes |
| `marts.fact_payments` | 103 886 | table de faits des paiements |
| `marts.fact_orders` | 99 441 | table de faits des commandes (4 clés de date) |
| `marts.dim_date` | 1 462 | dimension Date (hiérarchie année → trimestre → mois → jour) |
| `marts.dim_customers` | 99 441 | dimension Client |
| `marts.dim_customer` | 96 097 | dimension Client au grain **personne** |
| `marts.dim_products` | 32 951 | dimension Produit (catégorie traduite) |
| `marts.dim_sellers` | 3 095 | dimension Vendeur |
| `marts.dim_geography` | 19 016 | dimension Géographie (préfixe postal) |
| `marts.dim_payment_type` | 6 | dimension Type de paiement |
| `marts.dim_order_status` | 9 | dimension Statut de commande |

Le modèle dimensionnel est donc **prêt** pour le cube : le travail du TP3 est ce qui le
rend possible, et le cube n'ajoute que la couche de restitution.

## Installation (si un jour nécessaire)

Le cube exige une instance **SSAS**, absente de SQL Server Express :

1. télécharger les médias Developer :
   `SQL2022-SSEI-Dev.exe /ACTION=Download /MEDIATYPE=ISO /MEDIAPATH="C:\dev\sql2022"`
2. monter l'ISO, puis :
   `setup.exe /ConfigurationFile="<...>\cube\ssas_install_config.ini" /IACCEPTSQLSERVERLICENSETERMS /QUIET`
3. vérifier `Summary.txt` (`Final result: Passed`), puis le service
   `MSSQLServerOLAPService` sur le port 2383 ;
4. donner au compte du service l'accès à `marts` : `include/sql/05_ssas_service_access.sql` ;
5. Visual Studio 2022 + l'extension *Analysis Services Projects*.

Diagnostic d'une instance existante : `include/sql/05a_check_ssas_instance.sql`.
