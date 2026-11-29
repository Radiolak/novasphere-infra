# Fiche de cadrage — NovaSphere

Équipe : Groupe 5        Classe : 5SRC2

| Membre | Rôle | Compte GitHub |
|---|---|---|
| Alexis Francesco | Référent Git : réglages GitHub, chaîne CI/CD, environnement dev, documentation | Radiolak |
| Boran Yildiz | Référent AWS : Learner Lab, state partagé, secrets, sécurité et scan | Born-yz |
| Lou Engels | Module de l'équipe (pile web) et environnement prod | louengels123 |
| Reda Khoulfi | Extension (tests du module) et figeage de l'image des instances | rda952 |

Learner Lab de l'équipe (référent AWS) : Boran Yildiz, bucket de state `novasphere-tfstate-bor`.
Suppléant AWS : Alexis Francesco.

Dépôts publics : projet `Radiolak/novasphere-infra`, module `Radiolak/terraform-aws-web-stack`.
Collaborateurs : les membres de l'équipe, personne d'autre (ils accèdent aux secrets de la CI).

## Le contexte

NovaSphere est le portail web interne d'une entreprise fictive.
Les instances servent une page web qui affiche le nom de l'environnement, le serveur qui répond
et l'état du secret applicatif (« Secret chargé : oui »), sans jamais afficher sa valeur.
Deux environnements : `dev` (tests, déployé à chaque merge) et `prod` (déployé après approbation d'un autre membre).

## L'extension choisie

[x] Tests de module (`terraform test`)

Ce qu'elle exige en plus du socle : un fichier de tests dans le dépôt du module et un workflow qui les
lance à chaque pull request. Aucune ressource AWS et aucun coût : le fournisseur AWS est simulé
(`mock_provider`). Temps estimé : une demi-journée.

## Ce que l'équipe écarte, et pourquoi

- NAT Gateway : facturée à l'heure, inutile sans sous-réseau privé.
- Paire de clés SSH : aucun port SSH n'est ouvert, aucune instance ne l'utilise.
- Ansible : remplacé par un script de démarrage court.
- Workspaces Terraform : interdits par le cahier ; deux dossiers `envs/dev` et `envs/prod` à la place.
- HTTPS : le lab ne garantit pas l'accès à ACM ; risque trop élevé pour l'extension.
- Base de données RDS : facturée à l'heure, création et destruction trop longues pour des sessions de 4 h.

## Validation

Rendu le lundi 30/11 à 18:59 sur les repositories GitHub.
