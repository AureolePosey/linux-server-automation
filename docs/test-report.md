# Rapport de test — OPS-9

**Projet :** NordStack — Linux Server Automation  
**Environnement :** Ubuntu 24.04 LTS sous WSL 2  
**Date :** 9 décembre 2026  
**Dépôt testé :** clone HTTPS du dépôt public

## 1. Installation sur serveur vierge

Une nouvelle instance Ubuntu 24.04 a été créée et le dépôt cloné depuis GitHub.

### Garde-fou SSH

Le premier test a confirmé que le script refuse le durcissement SSH lorsque l'utilisateur administrateur configuré (`aureoledevops`) n'existe pas.

Message obtenu :
`[ERROR] L'utilisateur SSH aureoledevops n'existe pas.`

Pour poursuivre le test :
- Création d'une clé SSH Ed25519 pour `nordstack`.
- Installation de la clé publique dans `authorized_keys`.
- Adaptation locale de `SSH_ADMIN_USERS` à `nordstack`.
- Création du compte `deploy` par le processus d'installation.

## 2. Difficultés rencontrées

### OpenSSH absent

Le premier lancement a révélé l'absence de `openssh-server` et de `/etc/ssh/sshd_config`.

Correction : ajout de `openssh-server` dans `PACKAGES` de `config/settings.conf`.

### Conflit de ports sous WSL

La configuration des paquets a rencontré un conflit sur les ports 22 et 80.

Après un arrêt complet de WSL depuis PowerShell et son redémarrage, la commande `sudo dpkg --configure -a` a permis de terminer la configuration.

## 3. Installation et idempotence

La première exécution de `sudo ./setup.sh` a réussi :
- 6 étapes terminées.
- Compte `deploy` créé.
- SSH durci.
- Pare-feu UFW activé.
- Site Nginx déployé.
- Tâches Cron installées.

La deuxième exécution a également réussi :
- Paquets déjà installés.
- Compte et configurations déjà présents.
- Règles UFW déjà configurées.
- Site Nginx déjà à jour, sans rechargement inutile.
- Configuration Cron déjà à jour.

## 4. Vérifications fonctionnelles

| Vérification | Résultat |
|---|---|
| `curl -I http://localhost` | HTTP 200 |
| `curl -i http://localhost/health` | HTTP 200 |
| UFW | Actif |
| Entrant / sortant | DENY / ALLOW |
| SSH root | `permitrootlogin no` |
| SSH mot de passe | `passwordauthentication no` |
| Utilisateurs SSH autorisés | `nordstack`, `deploy` |
| Compte deploy | Créé |
| Cron | Actif et activé |

En-têtes de sécurité vérifiés :
- `X-Content-Type-Options: nosniff`
- `X-Frame-Options: SAMEORIGIN`
- `Referrer-Policy: strict-origin-when-cross-origin`

## 5. Vérification automatique de Cron

Le journal `check_services.log` confirme deux exécutions automatiques :

- 00:00:01 : Nginx actif, SSH opérationnel, endpoint `/health` en HTTP 200.
- 00:05:00 : mêmes contrôles réussis.

Toutes les vérifications de services ont réussi.

## 6. Vérification de la sauvegarde

Une exécution manuelle de `tools/backup.sh` a réussi.

Archive créée et vérifiée :
`/var/backups/mon-site/backup_20261209_000540.tar.gz`

Taille : environ 1,1 Ko.  
Permissions : `600`, propriétaire `root`.

Le journal commun confirme la réussite de la sauvegarde.

**À noter :** la sauvegarde a été testée manuellement. Son exécution automatique quotidienne est programmée à 02 h 00 ; elle n'a pas encore été observée pendant ce test.

## 7. Contrôles qualité

Sur la branche OPS-9 du dépôt principal :
- ShellCheck : aucune anomalie.
- Syntaxe Bash (`bash -n`) : aucune erreur.
- `git diff --check` : aucune erreur.
