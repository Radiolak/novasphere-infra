# Sécurité

## Les secrets et où ils vivent
| Secret | Emplacement |
|---|---|
| Identifiants de session du lab | `~/.aws/credentials` du référent AWS, secrets GitHub `AWS_*` |
| Mot de passe applicatif | Secret GitHub `DB_PASSWORD`, SSM `/novasphere/<env>/db_password` (SecureString), `/etc/novasphere/app.conf` (640, root) sur l'instance |

## Politique IAM que l'instance devrait avoir
    {"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":"ssm:GetParameter",
    "Resource":"arn:aws:ssm:us-east-1:<compte>:parameter/novasphere/dev/*"}]}

Pour prod, le chemin est `/novasphere/prod/*`. Le lab impose `LabInstanceProfile` (rôle `LabRole`), plus large.
Session Manager demande des droits en plus (`AmazonSSMManagedInstanceCore`).
Attention : cette politique autorise aussi `ssm:GetParameter` sur tous les paramètres. Il faut alors un `Deny` explicite sur les chemins des autres environnements.

## Authentification de la CI et écart avec OIDC
Dans le lab, la CI utilise des identifiants de session stockés en secrets, renouvelés à chaque Start Lab.
Le lab refuse la création du fournisseur OIDC. Dans un compte classique, OIDC donne un jeton court sans clé stockée.
La condition `sub` indique quel dépôt demande le jeton.
AWS accepte seulement le dépôt `Radiolak/novasphere-infra`.
Un autre dépôt ne peut pas prendre le rôle.

## Résultats du scan et traitement de chacun
checkov 3.4.11, le 30/11/2026 : `checkov -d <dépôt> --framework terraform --compact --quiet --skip-download`.

| Dépôt | Premier scan | Après traitement |
|---|---|---|
| `terraform-aws-web-stack` | 19 réussis, 13 échecs | 22 réussis, 0 échec, 10 exceptions motivées (`v1.2.0`) |
| `novasphere-infra` | 10 réussis, 6 échecs | Code inchangé, les 6 échecs sont documentés ci-dessous |

| Contrôle | Nb | Traitement | Raison |
|---|---|---|---|
| `CKV_AWS_23` | 2 | Corrigé | Descriptions des Security Groups et des règles de sortie |
| `CKV_AWS_131` | 1 | Corrigé | `drop_invalid_header_fields = true` sur l'ALB |
| `CKV_AWS_2`, `CKV_AWS_103`, `CKV_AWS_378`, `CKV2_AWS_20` | 4 | Documenté | HTTPS demande un certificat, le lab ne fournit pas de domaine |
| `CKV_AWS_260` | 1 | Documenté | Site public, seul l'ALB est ouvert sur le port 80 |
| `CKV_AWS_382` | 2 | Documenté | Instances : paquets et API AWS au démarrage. ALB : restriction possible mais non faite |
| `CKV_AWS_150` | 1 | Documenté | La protection bloquerait `terraform destroy` |
| `CKV_AWS_91`, `CKV2_AWS_28` | 2 | Documenté | Logs d'accès et WAF hors périmètre |
| `CKV_TF_1` | 4 | Documenté | Module de l'équipe désigné par un tag, comme le demande le cahier. Module VPC en `~> 6.0`, qui accepte les mises à jour 6.x |
| `CKV_AWS_337` | 2 | Documenté | Paramètre chiffré avec la clé gérée par AWS, pas de clé KMS propre |

Limite : les modules publics n'ont pas été téléchargés, donc pas scannés.

## Journaux publics de CI
Le dépôt est public, ses journaux aussi. GitHub masque les secrets. Le plan n'affiche pas une valeur en écriture seule.
L'identifiant du compte peut apparaître.

## Dérives traitées
Le contrôle se lance à la main : Actions > Terraform Apply > Run workflow > `drift`. Il exécute `terraform plan -detailed-exitcode` sur dev et prod, et le job est rouge si le plan n'est pas vide.

| Date | Dérive | Détection | Traitement |
|---|---|---|---|
| 30/11/2026 | Règle ajoutée à la main sur `novasphere-dev-web` : TCP 8080 depuis `10.0.0.0/16` | Run 46401895917 : `drift (dev)` rouge, « Derive detectee sur dev » | Le code fait foi : l'apply suivant (run 46423469904, PR #16) a supprimé la règle |
| 29/11/2026 | Une instance de prod terminée à la main (voir l'incident ci-dessous) | Aucune dérive Terraform : les instances appartiennent à l'ASG, qui en a lancé une nouvelle | Redéploiement complet le 30/11 |

Contrôle après traitement : run 46424930022, `drift (dev)` et `drift (prod)` verts (plan vide).

## Preuves (30/11/2026, dev et prod)
| Contrôle | Résultat constaté |
|---|---|
| Pages des deux ALB (12 requêtes chacun) | 4 serveurs, tous `Secret charge : oui` |
| Type du paramètre SSM | `SecureString` |
| `terraform state pull`, recherche de la valeur | Paramètre présent, valeur absente |
| `git log --all -S <valeur>` (`novasphere-infra`) | 0 commit |
| Script de démarrage (Launch Templates décodés) | Lit le paramètre, ne contient pas la valeur |
| Logs du dernier `Terraform Apply` réussi (825 lignes) | Valeur absente |
| IMDSv2 | `required` sur les 4 instances |
| `app.conf` (une instance de prod, `stat`) | `640 root:root`, 33 octets |

## Incident et limite
Le 29/11/2026, les deux instances de prod servaient `Secret charge : non`. Le journal de démarrage de l'une montre `AccessDeniedException` sur `ssm:GetParameter` (refus explicite d'une service control policy du lab). Plus tard, la même instance pouvait atteindre le paramètre. La cause du refus temporaire n'est pas déterminée.

Correction : `StartInstanceRefresh` étant refusé, une instance a été terminée et sa remplaçante a lu le secret. Le module `v1.1.0`, sans `instance_refresh`, a ensuite été déployé.

Le 30/11/2026, après une relance du lab, les 4 instances servaient de nouveau `Secret charge : non`. Elles avaient été recréées par les ASG au redémarrage du lab, et leur lecture unique du paramètre avait été refusée.

Correction : depuis le module `v1.3.0`, `bootstrap.sh` relit le paramètre toutes les 10 secondes pendant 5 minutes si la lecture échoue. Après le déploiement de la `v1.3.0`, les 4 instances servent `Secret charge : oui`.

Limite : si la lecture échoue encore au bout de 5 minutes, l'instance sert `Secret charge : non`. Il faut alors redéployer après le démarrage complet du lab.
