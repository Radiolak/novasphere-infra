# Architecture

## Schéma

```
                 GitHub (Radiolak/novasphere-infra)
  pull request --> plan en commentaire --> relecture + merge
                                               |
                         push sur main --> apply-dev --> [approbation] --> apply-prod
                                               |                              |
  Learner Lab du référent AWS (us-east-1)      v                              v
  +-------------------------+   +--------------------------+   +--------------------------+
  | Bucket S3 du state      |   | envs/dev  (VPC 2 zones)  |   | envs/prod (VPC 2 zones)  |
  | novasphere-tfstate-bor  |   |  Internet -> ALB :80     |   |  Internet -> ALB :80     |
  | versionné, chiffré,     |   |   -> target group        |   |   -> target group        |
  | verrou use_lockfile     |   |   -> ASG 2 x t3.micro    |   |   -> ASG 2 x t3.small    |
  | novasphere/dev/...      |   |      (IMDSv2, SG <- ALB) |   |      (IMDSv2, SG <- ALB) |
  | novasphere/prod/...     |   |   -> lit au démarrage    |   |   -> lit au démarrage    |
  +-------------------------+   |  /novasphere/dev/        |   |  /novasphere/prod/       |
                                |   db_password            |   |   db_password            |
                                +--------------------------+   +--------------------------+
```

La pile web (Security Groups, Launch Template, ALB, target group, listener, ASG) vient du module de
l'équipe `Radiolak/terraform-aws-web-stack`, appelé au même tag par dev et prod. Le VPC vient du module
public `terraform-aws-modules/vpc/aws`.

Le trajet du secret : secret d'environnement GitHub `DB_PASSWORD` → variable `TF_VAR_db_password` du job
→ variable Terraform `ephemeral` → argument en écriture seule `value_wo` → paramètre `SecureString` dans
Parameter Store. Au démarrage, chaque instance lit le paramètre de son environnement avec son profil IAM
et l'écrit dans `/etc/novasphere/app.conf` (mode 0640). La page affiche seulement « Secret chargé : oui ».

## Décisions et alternatives écartées

| # | Décision | Alternative écartée | Raison |
|---|---|---|---|
| 1 | Deux répertoires `envs/dev` et `envs/prod`, même code | Workspaces Terraform | Interdits par le cahier ; un répertoire par environnement isole le state et la CI |
| 2 | Un bucket S3, une clé par environnement, `use_lockfile = true` | Table DynamoDB de verrou | `dynamodb_table` est déprécié ; le verrou natif S3 suffit |
| 3 | Module d'équipe dans son propre dépôt, appelé par tag | Chemin local `../../modules` | Version figée et partagée par dev et prod ; une évolution = un nouveau tag |
| 4 | Sous-réseaux publics, pas de NAT Gateway | Sous-réseaux privés + NAT | NAT facturée à l'heure ; le SG des instances n'accepte que l'ALB |
| 5 | Règles de SG en blocs `ingress` | Ressources de règle séparées | Une règle ajoutée à la main apparaît dans le plan : la dérive est détectée |
| 6 | Nouveau groupe de serveurs à chaque version du Launch Template (`create_before_destroy` + `replace_triggered_by`) | `instance_refresh` | Le Learner Lab interdit `StartInstanceRefresh` ; le nouveau groupe est créé et sain avant la suppression de l'ancien |
| 7 | Debian 12 + script de démarrage court | Image Packer, Ansible | Script déjà éprouvé en séance ; pas d'accès SSH pour Ansible |
| 8 | Secret en `value_wo` (écriture seule), variable `ephemeral` | Argument `value` classique | La valeur n'entre ni dans le plan ni dans le state |
| 9 | Un secret `DB_PASSWORD` par environnement GitHub (dev, prod) | Un secret de dépôt unique | La prod ne lit jamais le secret de dev ; le secret de prod n'est lisible que par un job approuvé |
| 10 | Pas de paire de clés, aucun port 22 | Accès SSH administrateur | Administration par Session Manager (agent SSM installé au démarrage) |
| 11 | Déclenchement manuel `mode: apply` ou `drift` | Tâche planifiée la nuit | Les identifiants du lab expirent après 4 h ; redéploiement par la CI à chaque session |
| 12 | Identifiants de session du lab en secrets GitHub | Fédération OIDC | OIDC refusé dans le lab ; version entreprise dans `ci_oidc_compte_classique.tf.exemple` |
| 13 | Prod protégée : relecteurs requis, pas d'auto-approbation, branche `main` seulement | Déploiement automatique de la prod | Un second membre valide chaque mise en production |

## Extension choisie

Tests de module : `terraform test` dans le dépôt du module (`tests/pile_web.tftest.hcl`), avec un fournisseur
AWS simulé (`mock_provider`), exécutés par la CI à chaque pull request du module. Ils contrôlent :
IMDSv2 exigé, SG web ouvert au SG de l'ALB seulement (aucun bloc CIDR), ASG à 2 instances au moins,
refus d'un environnement autre que dev ou prod, refus d'un seul sous-réseau.

## Limites connues (Learner Lab)

- `LabInstanceProfile` lit tous les paramètres : dans le lab, dev peut lire le secret de prod. La politique
  idéale (lecture limitée au chemin de l'environnement) est dans `iam_compte_classique.tf.exemple` et `SECURITE.md`.
- Les identifiants de la CI durent 4 h et sont recopiés à chaque session (`scripts/ci-secrets.sh`).
- Aucune ressource ne tourne entre deux sessions : l'infrastructure est détruite en fin de session, seul le bucket reste.
