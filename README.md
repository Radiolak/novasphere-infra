# novasphere-infra

Infrastructure web NovaSphere sur AWS, en deux environnements (`dev`, `prod`), déployée par GitHub Actions.
Chaque environnement : un VPC sur deux zones, un Application Load Balancer, un groupe d'auto-scaling
de 2 instances, un secret dans Parameter Store. La pile web vient du module de l'équipe
[`terraform-aws-web-stack`](https://github.com/Radiolak/terraform-aws-web-stack), appelé par tag.

Schéma et décisions : `ARCHITECTURE.md`. Secrets et sécurité : `SECURITE.md`. Règles d'équipe : `CONTRIBUTING.md`.

## 1. Prérequis

| Outil | Version | Vérification |
|---|---|---|
| Terraform | 1.14 ou plus (la CI utilise 1.17.1) | `terraform version` |
| AWS CLI | 2.x | `aws --version` |
| GitHub CLI | 2.31 ou plus, connecté | `gh auth status` |
| Git | 2.30 ou plus | `git --version` |
| Un AWS Academy Learner Lab | session ouverte (Start Lab) | `aws sts get-caller-identity` |

Région : `us-east-1`. Les membres sans identifiant AWS ont seulement besoin de Terraform, Git et `gh`.

Sous Windows, utiliser **Git Bash** et taper une fois par terminal :

```bash
export MSYS_NO_PATHCONV=1   # sinon Git Bash transforme /novasphere/... en chemin Windows
```

## 2. Une seule fois : le bucket de state

Le Learner Lab refuse la ressource Terraform `aws_s3_bucket` : le bucket se crée à la CLI.
Le nom d'un bucket est unique dans tout AWS (l'équipe utilise `novasphere-tfstate-bor`).

```bash
export BUCKET=novasphere-tfstate-<trigramme>
aws s3api create-bucket --bucket "$BUCKET" --region us-east-1
aws s3api put-bucket-versioning --bucket "$BUCKET" --versioning-configuration Status=Enabled
aws s3api put-bucket-encryption --bucket "$BUCKET" --server-side-encryption-configuration \
  '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
aws s3api put-public-access-block --bucket "$BUCKET" --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
```

Vérification : `aws s3api get-bucket-versioning --bucket "$BUCKET"` affiche `Enabled`.
Mettre ce nom dans `bucket` de `envs/dev/backend.tf` et `envs/prod/backend.tf` (par pull request).

## 3. Une seule fois : réglages GitHub

1. Settings > Environments : `dev` sans relecteur ; `prod` avec les autres membres en relecteurs requis,
   « Prevent self-review », branches protégées seulement.
2. Variable du dépôt : `gh variable set OWNER --body <trigramme>`.
3. Secret applicatif, un par environnement (la valeur ne s'affiche jamais) :

```bash
VAL=$(openssl rand -base64 24)
printf '%s' "$VAL" | gh secret set DB_PASSWORD --env dev
printf '%s\n' "$VAL" | sha256sum | cut -c1-8     # empreinte a noter dans SECURITE.md
unset VAL
# meme chose avec --env prod
```

Vérification : `gh secret list --env dev` et `gh secret list --env prod` affichent `DB_PASSWORD`.

## 4. À chaque session de travail

```bash
# 1. Start Lab, puis copier le bloc « AWS CLI » de AWS Details dans ~/.aws/credentials
aws sts get-caller-identity
# 2. Identifiants du lab vers les secrets du depot (valables 4 h)
bash scripts/ci-secrets.sh
# 3. Deployer dev puis prod par la CI
gh workflow run terraform-apply.yml -f mode=apply
```

Puis un autre membre approuve `apply-prod` (Actions > le run > Review deployments).

## 5. Vérifier

L'adresse de chaque ALB est dans le log du job (étape « Adresse de l'ALB »). Attendre 3 à 5 minutes
après l'apply : les instances s'amorcent et passent le contrôle de santé.

```bash
curl -s http://<alb_dns_name de dev>/    # affiche « NovaSphere - dev » et « Secret charge : oui »
curl -s http://<alb_dns_name de prod>/   # affiche « NovaSphere - prod » et « Secret charge : oui »
aws ssm get-parameter --name /novasphere/dev/db_password --query Parameter.Type --output text   # SecureString
```

Ne jamais ajouter `--with-decryption` à la dernière commande : la valeur s'afficherait.

Dérive : `gh workflow run terraform-apply.yml -f mode=drift`. Les jobs `drift (dev)` et `drift (prod)`
doivent être verts (le contrôle de prod attend une approbation).

## 6. Faire un changement

1. `git checkout -b feat/<sujet>` ; modifier `envs/dev` **et** `envs/prod` de la même façon.
2. `terraform fmt -recursive` ; puis, sans identifiant AWS :
   `terraform -chdir=envs/dev init -backend=false && terraform -chdir=envs/dev validate`.
3. Pousser, ouvrir la pull request. Le plan de dev apparaît en commentaire.
4. Un autre membre lit le plan et approuve. Merge : `apply-dev`, puis `apply-prod` après approbation.

Changer la version du module : publier un nouveau tag dans le dépôt du module, puis changer `ref=`
dans `envs/dev/main.tf` et `envs/prod/main.tf` dans la même pull request.

## 7. Détruire (fin de session, poste du référent AWS)

```bash
cp envs/dev/terraform.tfvars.example envs/dev/terraform.tfvars     # une fois
cp envs/prod/terraform.tfvars.example envs/prod/terraform.tfvars   # une fois
export TF_VAR_db_password=inutile-pour-destroy   # obligatoire mais non utilise par destroy
terraform -chdir=envs/dev init && terraform -chdir=envs/dev destroy
terraform -chdir=envs/prod init && terraform -chdir=envs/prod destroy
unset TF_VAR_db_password
aws elbv2 describe-load-balancers --query 'LoadBalancers[].LoadBalancerName'   # doit afficher []
```

Le bucket de state reste.

## 8. Changer de lab (le référent AWS est absent)

1. Le suppléant ouvre son lab, crée son bucket (section 2), lance `bash scripts/ci-secrets.sh`.
2. Pull request qui change seulement `bucket` dans les deux `backend.tf`. Le plan propose de tout créer.
3. Merge, approbation de prod. Les secrets `DB_PASSWORD` ne changent pas (ils sont dans GitHub).
4. Au retour du référent : le suppléant détruit tout dans son lab, puis pull request qui remet
   le bucket du référent, puis le référent lance `bash scripts/ci-secrets.sh`.
