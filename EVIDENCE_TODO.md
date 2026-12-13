# EVIDENCE_TODO — ci-aibol-amantai-2384

Что снять для REPORT.md. На **каждом** скриншоте должен быть виден префикс
`ci-aibol-amantai-2384`. Вывод команд сохраняй в `evidence/<файл>.txt`, скриншоты в
`evidence/<файл>.png`. Отмечай `[x]`, когда готово.

## 0. Только вручную (Claude этого сделать не может)

- [ ] Запустить Learner Lab (Start Lab) и дождаться зелёного индикатора. **Кнопку Reset никогда не нажимать.**
- [ ] Скопировать 3 значения из «AWS Details» в переменные окружения (НЕ в файлы):
  ```powershell
  $env:AWS_ACCESS_KEY_ID="..."; $env:AWS_SECRET_ACCESS_KEY="..."; $env:AWS_SESSION_TOKEN="..."
  aws sts get-caller-identity   # проверка
  ```
- [ ] Вписать свой student ID в `terraform/terraform.tfvars` (`app_owner`).
- [ ] Скриншот счётчика расходов лабы в начале и в конце проекта (вместо AWS Budgets).
- [ ] Все скриншоты консоли и живое демо / видео делаешь сам.

## Каждая сессия

- [ ] Время `terraform apply` (Measure-Command) → REPORT §11
- [ ] Время `terraform destroy` + строка в COST_LOG.md
- [ ] **`terraform destroy` в конце КАЖДОЙ сессии** (один NAT стоит ~$1.2 в сутки, даже если ничего не делаешь)

## R2 / §3 Networking (модуль network)

Выполнять из `terraform/` после `terraform apply`:

- [x] `net-01-plan.txt`: `terraform plan -out=tfplan` (сколько ресурсов будет создано). Сам файл tfplan не коммитить.
- [x] `net-02-outputs.txt`: `terraform output subnet_plan` и `terraform output security_group_ids`
- [x] `net-03-vpc.txt`:
  ```
  aws ec2 describe-vpcs --filters Name=tag:Project,Values=ci-aibol-amantai-2384 --query "Vpcs[].{Id:VpcId,Cidr:CidrBlock,Name:Tags[?Key=='Name']|[0].Value}" --output table
  ```
- [x] `net-04-subnets.txt`: 6 подсетей, 3 tier × 2 AZ:
  ```
  aws ec2 describe-subnets --filters Name=tag:Project,Values=ci-aibol-amantai-2384 --query "Subnets[].{Name:Tags[?Key=='Name']|[0].Value,AZ:AvailabilityZone,Cidr:CidrBlock,PublicIP:MapPublicIpOnLaunch}" --output table
  ```
- [x] `net-05-routes.txt`: public → igw, private-a/b → один и тот же nat:
  ```
  aws ec2 describe-route-tables --filters Name=tag:Project,Values=ci-aibol-amantai-2384 --query "RouteTables[].{Name:Tags[?Key=='Name']|[0].Value,Routes:Routes[].[DestinationCidrBlock,GatewayId,NatGatewayId]}" --output json
  ```
- [x] `net-06-sg-rules.txt`: таблица правил SG (источник = ссылка на SG, не CIDR):
  ```
  aws ec2 describe-security-group-rules --filters Name=tag:Project,Values=ci-aibol-amantai-2384 --query "SecurityGroupRules[].{Name:Tags[?Key=='Name']|[0].Value,Egress:IsEgress,Proto:IpProtocol,From:FromPort,To:ToPort,Cidr:CidrIpv4,RefSG:ReferencedGroupInfo.GroupId}" --output table
  ```
- [x] `net-07-no-public-inbound.txt`: доказательство, что 0.0.0.0/0 inbound есть только у ALB на 80/443:
  ```
  aws ec2 describe-security-group-rules --filters Name=tag:Project,Values=ci-aibol-amantai-2384 --query "SecurityGroupRules[?!IsEgress && CidrIpv4=='0.0.0.0/0'].[GroupId,FromPort,ToPort]" --output table
  ```
- [x] `net-08-nacl.txt`: NACL на db-подсетях (правила 100/101/110/111/190/200 и outbound):
  ```
  aws ec2 describe-network-acls --filters Name=tag:Name,Values=ci-aibol-amantai-2384-nacl-db --output json
  ```
- [x] (2026-12-09) `net-09-resource-map.png`: **скриншот** VPC → Your VPCs → `ci-aibol-amantai-2384-vpc` → вкладка «Resource map» (видны подсети, route tables, IGW, NAT)
- [x] `net-10-nat.txt`: снято через CLI (один NAT в `public-a`). Скриншот `net-10-nat.png` по желанию, в следующую сессию
- [x] `net-99-destroy.txt` + `net-99-teardown-check.txt`: destroy 52/52 за 91 с, проверка, что в AWS ничего не осталось

### Тест «БД недоступна» (делаем после шага database, когда есть инстансы)

- [x] (2026-12-09) `net-11-db-no-public-ip.txt`: у DB-инстансов нет публичного IP (+ проверка с ноутбука: NAT EIP:5432 и 10.204.20.10:5432 → False):
  ```
  aws ec2 describe-instances --filters Name=tag:Project,Values=ci-aibol-amantai-2384 Name=tag:Tier,Values=db --query "Reservations[].Instances[].{Name:Tags[?Key=='Name']|[0].Value,Private:PrivateIpAddress,Public:PublicIpAddress}" --output table
  ```
- [x] **заменено** на `net-12-from-public-probe.txt` (t3.micro в public-a → 10.204.20.10/21.10:5432 = BLOCKED, timeout). Reachability Analyzer не запускали (экономия $0.10/анализ); по желанию: `net-12-reachability-internet.png`: VPC Reachability Analyzer: source = IGW, destination = ENI БД, порт 5432 → **Not reachable** (~$0.10 за анализ)
- [ ] (необязательно, если хватит probe-теста) `net-13-reachability-public.png`: Reachability Analyzer: source = ENI ALB (публичный tier), destination = ENI БД, порт 5432 → **Not reachable**
- [x] **снято как** `net-13-from-app-probe.txt` (t3.micro в app-a с sg-app → CONNECTED на оба IP). Исходный план: `net-14-db-from-app.txt`: для контраста с k3s-ноды через SSM: `nc -vz -w 3 <db-private-ip> 5432` → succeeded

## R8 / §8 Identity и секреты (модуль security)

Снимать после `terraform apply`, в ту же сессию, что и шаг database:

- [x] (как `sec-01-secrets-list.png`) `sec-01-secrets-list.txt`: 6 секретов с префиксом, зашифрованы нашим KMS (ЗНАЧЕНИЯ НЕ ПОКАЗЫВАЕМ):
  ```
  aws secretsmanager list-secrets --filters Key=name,Values=ci-aibol-amantai-2384/ --query "SecretList[].{Name:Name,Kms:KmsKeyId,Rotation:RotationEnabled}" --output table
  ```
- [~] (как `sec-02-kms.png`, без ротации) `sec-02-kms.txt`: ключ, алиас, ротация включена:
  ```
  aws kms describe-key --key-id alias/ci-aibol-amantai-2384 --query "KeyMetadata.{Id:KeyId,State:KeyState,Manager:KeyManager}" --output table
  aws kms get-key-rotation-status --key-id alias/ci-aibol-amantai-2384
  ```
- [x] (2026-12-12) `sec-03-outputs-no-secrets.txt`: в outputs только имена и ARN:
  ```
  terraform output secret_names
  terraform output | Select-String -Pattern "password|result"   # пустой вывод = OK
  ```
- [x] (2026-12-12) `sec-04-no-iam-resources.txt`: в коде нет IAM-ресурсов (лаба запрещает):
  ```
  git grep -nE "resource \"aws_iam_(role|user|policy|instance_profile)" -- terraform/   # пустой вывод = OK
  ```
- [-] `sec-05-labrole.png`: не снят: сессия лабы уже закрыта (Learner Lab), консоль IAM недоступна; вместо скриншота — `docs/iam/k3s-node-policy.json`, `docs/iam/db-node-policy.json` (REPORT §8)
- [x] DB-ноды: права `-r-------- postgres` видны в `db-03-status-primary.txt` (раздел «secret files»). Поды k3s: снято как `k8s-08-secret.txt` (2026-12-12): файлы в `/run/secrets/campus`, `-r--r----- root app`, в env только `*_FILE`
- [x] (шаг CI) gitleaks на всей истории: зелёный в CI-прогоне #16 (2026-12-12); скриншот лога: `ci-05-trivy-gitleaks-logs.png`

## R6 / §6 Storage (модуль storage)

- [x] (2026-12-09) `st-01-bucket-settings.txt`:
  ```
  aws s3api get-bucket-versioning --bucket ci-aibol-amantai-2384-files
  aws s3api get-public-access-block --bucket ci-aibol-amantai-2384-files
  aws s3api get-bucket-encryption --bucket ci-aibol-amantai-2384-files
  aws s3api get-bucket-ownership-controls --bucket ci-aibol-amantai-2384-files
  aws s3api get-bucket-policy --bucket ci-aibol-amantai-2384-files --query Policy --output text
  ```
- [x] (2026-12-09) `st-02-lifecycle.json`: lifecycle JSON для отчёта:
  ```
  aws s3api get-bucket-lifecycle-configuration --bucket ci-aibol-amantai-2384-files > ..\evidence\st-02-lifecycle.json
  ```
- [x] (2026-12-12) `st-03-public-denied.txt`: анонимный доступ запрещён (403):
  ```
  echo test > t.txt; aws s3 cp t.txt s3://ci-aibol-amantai-2384-files/items/t.txt
  curl -s -o NUL -w "%{http_code}" https://ci-aibol-amantai-2384-files.s3.amazonaws.com/items/t.txt   # ожидаем 403
  ```
- [x] (2026-12-12) `st-04-http-denied.txt`: запрос по HTTP (без TLS) отклоняется bucket policy (explicit deny):
  ```
  aws s3 ls s3://ci-aibol-amantai-2384-files --endpoint-url http://s3.us-east-1.amazonaws.com   # ожидаем AccessDenied
  ```
- [x] (2026-12-12) `st-05-versions.txt`: загрузить t.txt два раза → `aws s3api list-object-versions --bucket ci-aibol-amantai-2384-files --prefix items/t.txt` (видны 2 версии)
- [x] `st-06-bucket.png` (+ `st-07`…`st-09`): **скриншот** S3 → бакет → вкладки Properties (Versioning, Encryption) и Permissions (Block public access)
- [ ] (после изменения приложения) `st-07-presigned.txt` (= `k8s-11-presigned.txt` ниже): presigned URL работает (200), после истечения срока → 403 `Request has expired`. **В сессии 4 не снято**

## R7 / §7 Self-hosted database (модуль database)

Подключение к нодам: только SSM (SSH нет). ID берём из `terraform output db_instance_ids`:
```
aws ssm start-session --target <i-primary>     # дальше: sudo -i
```
Bootstrap занимает ~5–8 минут после `apply`. Прогресс: `sudo tail -f /var/log/campus-db-bootstrap.log`
(в конце должна быть строка `bootstrap finished`).

- [x] (2026-12-09, файл `net-11-db-no-public-ip.txt`) `db-01-instances.txt`: две ноды в разных AZ, без публичного IP:
  ```
  aws ec2 describe-instances --filters Name=tag:Project,Values=ci-aibol-amantai-2384 Name=tag:Tier,Values=db Name=instance-state-name,Values=running --query "Reservations[].Instances[].{Name:Tags[?Key=='Name']|[0].Value,Role:Tags[?Key=='DbRole']|[0].Value,AZ:Placement.AvailabilityZone,Private:PrivateIpAddress,Public:PublicIpAddress,Type:InstanceType}" --output table
  ```
  (этот же вывод закрывает `net-11-db-no-public-ip`)
- [x] (2026-12-09) `db-02-volumes.txt`: отдельный data-диск, зашифрован KMS:
  ```
  aws ec2 describe-volumes --filters Name=tag:Project,Values=ci-aibol-amantai-2384 Name=tag:Tier,Values=db --query "Volumes[].{Name:Tags[?Key=='Name']|[0].Value,Size:Size,Type:VolumeType,Encrypted:Encrypted,Kms:KmsKeyId,AZ:AvailabilityZone}" --output table
  ```
- [x] (2026-12-09) `db-03-status-primary.txt`: на primary `sudo /usr/local/lib/campus-db/db-status.sh`: версия, lsblk/df (данные на отдельном диске), `systemctl status`, `ss -tulpn` (5432 только на localhost + 10.204.20.10), права файлов секретов `-r-------- postgres`, `pg_stat_replication` (state = streaming), роли
- [x] (2026-12-09) `db-04-status-replica.txt`: то же на replica: `in_recovery = t`, `pg_stat_wal_receiver` status = streaming, replay_age
- [x] (2026-12-09, файл `db-05-demo.txt`) `db-05-roles-and-policy.txt`: на primary `sudo /usr/local/lib/campus-db/db-demo.sh`. Ожидаем:
  - app_rw: INSERT OK, `CREATE TABLE` → *permission denied for schema public*, `DROP TABLE` → *must be owner*
  - app_ro: SELECT OK, INSERT → *read-only transaction*, в READ WRITE → *permission denied for table items*
  - credcheck: 9 и 12 символов, 19 без заглавных → ERROR; 19 без символа → CREATE ROLE
- [x] (2026-12-09, файл `db-09-replication-proof.txt`) `db-06-replication-proof.txt`: строка, вставленная на primary (db-demo.sh), видна на replica:
  `sudo -u postgres psql -d campus -c "select id,title from items order by id desc limit 3"` на replica
- [x] (2026-12-09, файл `db-06-backup-snapshot-run.txt`) `db-07-backups.txt`: через 15+ минут после bootstrap:
  ```
  aws s3 ls s3://ci-aibol-amantai-2384-files/backups/campus/
  ```
  + на primary `journalctl -u pg-backup.service -n 10 --no-pager` и `systemctl list-timers`
- [x] (2026-12-09, файл `db-07-snapshots.json`; **скриншот консоли EC2 → Snapshots снимает студент**) `db-08-snapshots.txt`: снапшоты data-диска раз в 15 минут:
  ```
  aws ec2 describe-snapshots --owner-ids self --filters Name=tag:Project,Values=ci-aibol-amantai-2384 --query "sort_by(Snapshots,&StartTime)[].{Id:SnapshotId,Vol:VolumeId,Start:StartTime,State:State,Name:Tags[?Key=='Name']|[0].Value}" --output table
  ```
- [x] (2026-12-09, файл `db-08-restore-test.txt`: 3 s, PASS) `db-09-restore-test.txt`: на primary `sudo /usr/local/lib/campus-db/restore-test.sh` → `TOTAL restore time ... RESULT: PASS`
- [ ] `db-10-failover.txt`: **drill** (время засекаем с момента остановки primary). **В сессии 4 не сделан**, следующая сессия:
  1. с ноутбука: `Get-Date; aws ec2 stop-instances --instance-ids <i-primary>`
  2. на replica: `sudo /usr/local/lib/campus-db/failover.sh` (покажет lag = потерю данных, время promote)
  3. после шага k3s: переключить `DB_HOST` приложения и дождаться `/readyz` = 200, затем `Get-Date`
  4. записать RTO (t1 − t0) и RPO (lag) в REPORT §7
- [x] (2026-12-09, без Reachability Analyzer: `net-11` ноутбук, `net-12` probe-public = BLOCKED, `net-13` probe-app = CONNECTED) `db-11-db-unreachable`: Reachability Analyzer IGW → ENI БД:5432 = not reachable (см. net-12/13)
- [x] `db-12-password-ci.png`: скриншот шага CI «Password policy (variant … min 13, symbol not required)» зелёный
- [x] (2026-12-12) `db-15-s3-backups-2026-12-12.txt`: 11 dump'ов в S3 (каждые ~15 мин, 18:30–21:00) и 11 снапшотов, снято перед destroy
- [x] (2026-12-12) после сессии 4: `bash scripts/cleanup-db-snapshots.sh --delete` → 11 удалено, 0 осталось (в конце `destroy-03-teardown-check.txt`). **Повторять после каждой сессии**

## Пробелы шагов 1–3 (снять в следующую живую сессию, вместе с шагом 4)

Это то, на что REPORT.md сейчас ссылается как TODO. Ничего из этого ещё не снято:

- [x] Скриншоты 2026-12-09 закоммичены (`255d0e5`): `net-06b-sg-list-console.png`, `net-06c-sg-db-inbound.png`,
  `net-09-resource-map.png`, `db-01-instances-console.png`, `db-02b-volumes-console.png`, `db-10-snapshots-console.png`,
  `db-11-s3-backups.png`, `sec-01-secrets-list.png`, `sec-02-kms.png`, `st-06-bucket.png`, `st-07-permissions-console.png`,
  `st-08-properties-console.png`, `st-09-lifecycle-console.png`, `ci-01-failed-ruff.png`, `ci-01b-failed-run-summary.png`,
  `ci-02-green.png`
- [x] `cost-01-lab-counter-2026-12-12.png`: счётчик в начале сессии 4 ($0.2 of $50). Скриншота за 2026-12-09 нет.
  [ ] Счётчик в конце сессии 4 (обновляется с задержкой 8–12 ч): значение вписать в COST_LOG.md
- [x] (2026-12-12) `sec-02b-kms-rotation.txt`: `KeyRotationEnabled: true`, 365 дней (CLI требует key id, alias не принимает)
- [x] (2026-12-12) `sec-03-outputs-no-secrets.txt`
- [x] (2026-12-12) `sec-04-no-iam-resources.txt`
- [-] `sec-05-labrole.png`: не снят: сессия лабы уже закрыта (Learner Lab), консоль IAM недоступна; вместо скриншота — `docs/iam/k3s-node-policy.json`, `docs/iam/db-node-policy.json` (REPORT §8)
- [x] (2026-12-12) `st-03-public-denied.txt`, `st-04-http-denied.txt`, `st-05-versions.txt`
- [ ] `db-14-unattended-upgrades.txt` (номер db-11 занят скриншотом бэкапов): на DB-ноде `systemctl status unattended-upgrades --no-pager; cat /etc/apt/apt.conf.d/20auto-upgrades` (в отчёте сейчас утверждение только по коду)
- [ ] `db-12-ssh-socket.txt`: **находка**: `ss -tulpn` в `db-03` показывает, что на DB-нодах слушает порт 22 (`ssh.socket` Ubuntu 24.04). SG и NACL его не пропускают, но лучше отключить в bootstrap (`systemctl disable --now ssh.socket ssh.service`) и переснять `ss -tulpn`
- [x] `ci-01-failed-ruff.png`, `ci-01b-failed-run-summary.png`, `ci-02-green.png`
- [x] (2026-12-12) `db-13-check-password-api.txt`: POST `https://<alb>/api/admin/check-password`, 5 тестовых вводов (9, 12, 19 без заглавных → `ok: false`; 19 без символа и 22 с символом → `ok: true`). Литералы тестовых паролей сюда не пишем: gitleaks ловит строку вида JSON с ключом password
- [ ] Чистый замер `terraform apply` всей платформы. В сессии 4 apply снова шёл частями (WSL bash в PATH, KMS-баг ASG): `apply-01`…`apply-09`. Честного времени пока нет. Destroy 160 ресурсов = 282 с (`destroy-02`)

## Шаг 4: ECR + k3s + приложение (вживую, сессия 4, 2026-12-12)

Найдено и исправлено вживую (коммит `775de70`): KMS key policy для `AWSServiceRoleForAutoScaling`
(`apply-04`, `apply-06`, `apply-07`, скриншот `k8s-asg-kms-error.png`) и `envsubst` для namespace в `deploy.sh`
(`k8s-05a-deploy-failed-namespace.txt`).

Все kubectl-команды выполняются на k3s-сервере через SSM: `aws ssm start-session --target $(terraform output -raw k3s_server_id)`,
затем `sudo -i`.
- [x] (2026-12-12) `k8s-01-bootstrap.txt`: `tail -n 30 /var/log/campus-k3s-bootstrap.log` на сервере и на одном агенте (`bootstrap finished`)
- [x] (2026-12-12) `k8s-02-nodes.txt`: `kubectl get nodes -o wide -L topology.kubernetes.io/zone`: 1 server + 2 agents, зоны 1a/1b, у сервера taint
  (`kubectl describe node <server> | grep Taints`)
- [x] (2026-12-12) `k8s-03-system-pods.txt`: `kubectl get pods -A -o wide`: **ничего в Pending**, coredns/traefik/metrics-server Running
- [x] `k8s-04-ecr-scan.txt` (0 CRITICAL / 5 HIGH / 2 MEDIUM на amd64-манифесте: Docker пушит OCI index, скан привязан к манифесту, а не к тегу); `k8s-04-ecr.png`, `k8s-04b-ecr-scan-console.png`, `k8s-04c-ecr-index-no-scan.png` [x]; `compute-01-instances-running.png` [x] (EC2, запущенные инстансы). Исходный план: репозиторий IMMUTABLE, scan on push: `aws ecr describe-image-scan-findings --repository-name ci-aibol-amantai-2384-app --image-id imageTag=<sha>`
- [x] (2026-12-12) `k8s-05-deploy.txt` (+ неудачная первая попытка `k8s-05a-deploy-failed-namespace.txt`): вывод `deploy.sh <sha>` (rollout status OK)
- [x] (2026-12-12) `k8s-06-workload.txt`: `kubectl -n campus get deploy,rs,pods,svc,ingress,hpa,pdb -o wide`: поды на агентах в **разных зонах**
- [x] (2026-12-12) `k8s-07-pod-security.txt`: `kubectl -n campus get pod <pod> -o jsonpath='{.spec.securityContext}{.spec.containers[0].securityContext}'` + `kubectl -n campus exec <pod> -- id` (uid=10001)
- [x] (2026-12-12) `k8s-08-secret.txt`: `kubectl -n campus get secret campus-app-secrets -o jsonpath='{.data}' | jq 'keys'` (только ключи, **без значений**), `kubectl -n campus exec <pod> -- ls -l /run/secrets/campus`
- [~] заменено на `ci-07-deploy-log.txt` + `ci-08-rollback-state.txt` (история 1, 3, 4; две SHA + откат). Ручной `rollback.sh` не снят [ ]. Исходный план: `k8s-09-rollout-history.txt`: два деплоя (2 SHA) → `kubectl -n campus rollout history deploy/campus-app`, затем `rollback.sh` → снова history
- [x] сделано через CI #18 (`image_tag=doesnotexist`, 90s): состояние после отката в `ci-08-rollback-state.txt`. Исходный план: `k8s-10-bad-deploy-autorollback.txt`: деплой несуществующего тега (`deploy.sh doesnotexist`) → ImagePullBackOff → `ROLLOUT FAILED -> automatic rollback`, старые поды продолжают работать. Поставь `ROLLOUT_TIMEOUT=90s`, чтобы не ждать 5 минут
- [ ] **не снято в сессии 4**: `k8s-11-presigned.txt`: `curl -sk https://<alb>/api/items/<id>/attachment/url` → `curl -s -o /dev/null -w "%{http_code}" "<url>"` = 200; через 5+ минут тот же URL = 403 (`Request has expired`)
- [ ] `db-12-ssh-socket.txt`: `ss -tlnp | grep ':22' || echo "no ssh listener"` на DB-ноде и k3s-ноде (после фикса в bootstrap)

## Шаг 5: ALB + HTTPS + автоскейлинг + нагрузка (вживую, сессия 4, 2026-12-12)

- [x] `lb-01-target-health.txt`: оба агента `healthy`, health check `/readyz` на 30080
- [x] `lb-02-listeners.png` + `lb-02a-network-mapping.png`: Listeners (80 redirect, 443 HTTPS + policy) и Network mapping (2 зоны); `lb-01b-target-group-console.png`: target group в консоли
- [x] `lb-03-http-redirect.txt`: `301`, `Location: https://…:443/`
- [x] `lb-04-https.txt`: `/readyz` 200, `/info` 200 с `git_sha`, TLSv1.3, self-signed (openssl). Номер студента в `/info` заменён на `<student-id redacted>`
- [x] `lb-05-acm.png`: ACM → Certificates → импортированный сертификат
- [ ] `lb-06-scaling-policies.txt`: не снято (политика target tracking 60 % есть в коде `alb.tf`)
- Нагрузочный тест (k6 в Docker, `loadtest/stepped-root.js`, GET /, до 120 VU, 7 мин):
  - [x] `load-01-k6.txt` + `load-01-k6-summary.json`: 139 369 запросов, 332 req/s, p95 287 мс, 0 % ошибок
  - [x] `load-02-hpa-watch.txt`: снимки каждые 30 с + события HPA: 2 → 6 за 45 с (19:53:23 → 19:54:08), 6 → 2 в 20:03:53. Клип: снимает студент
  - [x] `load-03-top.txt`: пик ~160 m на под, агенты 36 % / 44 %
  - [x] `load-04-nodes.txt`: ASG 2/2 всё время, **scale-out не было** (CPU нод < 60 %, предел — генератор нагрузки с ноутбука). `load-04-asg-activity.png` [x]
  - [x] `load-05-dashboard.png`: CloudWatch dashboard за время теста; `load-05b-hpa-pods.png`: HPA и поды
- Self-healing (сессия 4):
  - [x] `drill-00-pod-delete.txt`: под удалён → 2/2 Ready через 8,6 с (1 × 502)
  - [x] `drill-01-curl-loop.txt`: 996 запросов, 1,2 % ошибок (5 × 502, 7 таймаутов), макс. пауза 16,4 с
  - [x] `drill-02-cluster-watch.txt`, `drill-03-asg-tg.txt`, `drill-04-terminate.txt`: агент 1a убит → новая нода Ready + цель healthy через 1 мин 17 с, поды 2/2 в обеих зонах через ≈ 3 мин
  - [x] `drill-04-asg-activity.png`, `drill-05-tg-targets.png`

## Шаг 6: CI/CD (вживую, сессия 4, 2026-12-12)

Перед сессией: GitHub → Settings → Secrets and variables → Actions:
- secrets `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN` (свежие из AWS Details);
- variable `DEPLOY_ENABLED=true`.

После destroy: секреты и `DEPLOY_ENABLED` удалить (в сессии 4 удалены до push прогона #19). **Скриншоты без значений**.
- [x] `ci-03-secrets-names.png`: страница Actions secrets (только имена)
- [x] `ci-04-green-pipeline.png`: граф прогона #16 (все jobs зелёные, rollback skipped); `ci-04b-deploy-steps.png`: шаги deploy
- [x] `ci-05-trivy-gitleaks-logs.png`: логи Trivy config / Trivy image и gitleaks в #16; `ci-05a-build-steps.png`: шаги build; `ci-05b-iac-scan-steps.png`: шаги iac-scan
- [x] `ci-05c-checkov-report.png`: отчёт Checkov (report-only): 15 failed в видимой части лога, итоги Passed/Skipped не сняты; разбор в REPORT §10
- [x] `ci-06-ecr-sha-tag.png`: ECR → Images: теги = полные SHA; `ci-06b-ecr-first-push.png`: первый push образа
- [x] `ci-07-deploy-log.txt`: деплой #16 со стороны кластера (SSM-команда CI, rollout history rev 2, `/info.git_sha` = `775de70`). Лог шага Deploy/Smoke из GitHub — скриншотом в `ci-04`/`ci-05`
- [x] `ci-08-rollback-state.txt`: состояние после автоотката #18 (`image_tag=doesnotexist`): история 1, 3, 4; образ `775de70`; старые поды не тронуты
- [x] `ci-09-auto-rollback.png`, `ci-09b-auto-rollback-log.png`, `ci-09c-auto-rollback-start.png`: красный #18, начало и лог автоотката
- [x] `ci-10-secrets-removed.png`, `ci-10b-variables-removed.png`: секреты и `DEPLOY_ENABLED` удалены
- [x] `ci-11-run19-deploy-skipped.png`: #19 (после destroy) success 1m42s, deploy/rollback skipped. Build: checkout, расчёт тега, сборка образа и Trivy image gate прошли; шаги AWS credentials и Push to ECR пропущены (секреты удалены)
- [x] `ci-11b-run19-build-skipped.png`: шаги build #19 со skipped push
- [x] `ci-12-run-history.png`: история прогонов после сессии 4
- [x] #17: отменён вручную студентом (workflow_dispatch запущен по ошибке)
- [ ] `ci-13-blocked-run.png` (бывший план `ci-08-blocked-run.png`, номер занят): временная ветка с `privileged: true` в k8s/ → `iac-scan` красный, build/deploy skipped. **Ветку потом удалить, в main не мерджить**
- [ ] `ci-14-manual-rollback.png` (бывший `ci-10-manual-rollback.png`): Run workflow → action=rollback → `rollout history` до/после
- [ ] `ci-15-ssm-history.png` (бывший `ci-11-ssm-history.png`): Systems Manager → Run Command → Command history

## Шаг 6: мониторинг (вживую, сессия 4, 2026-12-12)

- [x] `mon-01-dashboard.png`, `mon-01b-dashboard-db.png`: CloudWatch dashboards (приложение/ноды и БД); `mon-02b-alarms-console.png`: alarm'ы в консоли
- [x] `mon-02-alarms.txt`: 11 alarm'ов, все `OK`
- [ ] `mon-03-alarm-fire-resolve.png` + клип: на сервере `kubectl -n campus delete hpa campus-app && kubectl -n campus scale deploy/campus-app --replicas=0`, ждать ~3 мин → `unhealthy-targets` и `app-pods-ready-low` = ALARM → `deploy.sh <sha>` → OK. **Не сделано**
- [ ] `mon-04-5xx-alarm.png` (по желанию): при 0 подах ALB отдаёт 503 → `5xx-per-minute` ALARM
- [x] `mon-05-sns-topic.png`: SNS topic в консоли. [ ] Письмо ALARM/OK (`mon-05-sns-email.png`) не снято
- [x] `mon-06-log-groups.png`: Log groups `/ci-aibol-amantai-2384/app` и `/cluster`
- [x] `mon-07-request-id-query.txt` (текстом вместо `.png`): `x-request-id: 5d46e004bd1646a6` → Logs Insights нашёл запрос (GET /api/items, 200, 9,9 мс, под, нода). Скриншоты консоли: `mon-07-logs-insights.png`, `mon-07b-logs-insights-like.png` [x]
- [x] `mon-08-custom-metrics.txt`: 9 метрик `CampusPlatform` + `k8s-metrics.timer`
- [x] `mon-09-fluent-bit.txt`: DaemonSet 3/3, по поду на ноду
- [ ] `cost-02-budget.txt`: `TF_VAR_alert_email=... terraform apply -var enable_budget=true` → бюджет создан или AccessDenied. **Не пробовали**

## Teardown сессии 4

- [x] `destroy-01-plan.txt`, `destroy-02-destroy.txt`: 160 destroyed за 282 с
- [x] `destroy-03-teardown-check.txt`: ничего не осталось (бакет 404, ECR not found); снапшоты 11 → 0; **KMS-ключ в PendingDeletion до 2026-12-19**
- [x] скриншоты консоли после destroy: `destroy-04-ec2-empty.png`, `destroy-04b-ec2-terminated.png`, `destroy-05-alb-empty.png`, `destroy-06-vpc-only-default.png`, `destroy-07-nat-deleted.png`, `destroy-08-snapshots-empty.png`
- [x] COST_LOG.md: сессия 4 (~3,0 ч, ~$0,61)

## Следующие модули (будут дополнены)

- [ ] Шаг 7: failover БД (`db-10`), отказ зоны, restore на заполненной БД, presigned URL (`k8s-11`), `db-12-ssh-socket.txt`, `db-14-unattended-upgrades.txt`, blocked run и ручной rollback в CI, alarm fire/resolve
- [ ] Шаг 8: cost, Well-Architected, чистый apply с таймингом, попытка бюджета