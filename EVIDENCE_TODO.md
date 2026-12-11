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
- [ ] `sec-03-outputs-no-secrets.txt`: в outputs только имена и ARN:
  ```
  terraform output secret_names
  terraform output | Select-String -Pattern "password|result"   # пустой вывод = OK
  ```
- [ ] `sec-04-no-iam-resources.txt`: в коде нет IAM-ресурсов (лаба запрещает):
  ```
  git grep -nE "resource \"aws_iam_(role|user|policy|instance_profile)" -- terraform/   # пустой вывод = OK
  ```
- [ ] `sec-05-labrole.png`: **скриншот** IAM → Roles → LabRole (показать, что роль общая и широкая = gap; рядом `docs/iam/*.json`)
- [~] DB-ноды: права `-r-------- postgres` видны в `db-03-status-primary.txt` (раздел «secret files»). Осталось для k3s (шаг 4): `sec-06-file-perms.txt`: через SSM на ноде `ls -l /run/secrets/` → `-r-------- ... app`
- [ ] (шаг CI) gitleaks на всей истории: зелёный прогон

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
- [ ] `st-03-public-denied.txt`: анонимный доступ запрещён:
  ```
  echo test > t.txt; aws s3 cp t.txt s3://ci-aibol-amantai-2384-files/items/t.txt
  curl -s -o NUL -w "%{http_code}" https://ci-aibol-amantai-2384-files.s3.amazonaws.com/items/t.txt   # ожидаем 403
  ```
- [ ] `st-04-http-denied.txt`: запрос по HTTP (без TLS) отклоняется bucket policy:
  ```
  aws s3 ls s3://ci-aibol-amantai-2384-files --endpoint-url http://s3.us-east-1.amazonaws.com   # ожидаем AccessDenied
  ```
- [ ] `st-05-versions.txt`: загрузить t.txt два раза → `aws s3api list-object-versions --bucket ci-aibol-amantai-2384-files --prefix items/t.txt` (видны 2 версии)
- [x] `st-06-bucket.png` (+ `st-07`…`st-09`): **скриншот** S3 → бакет → вкладки Properties (Versioning, Encryption) и Permissions (Block public access)
- [ ] (после изменения приложения) `st-07-presigned.txt`: presigned URL работает (200), после истечения срока → 403 `Request has expired`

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
  - credcheck: `Short1Abc`, `Abcdefghij12`, `studentstartups2384` → ERROR; `StudentStartups2384` (без символа) → CREATE ROLE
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
- [ ] `db-10-failover.txt`: **drill** (время засекаем с момента остановки primary):
  1. с ноутбука: `Get-Date; aws ec2 stop-instances --instance-ids <i-primary>`
  2. на replica: `sudo /usr/local/lib/campus-db/failover.sh` (покажет lag = потерю данных, время promote)
  3. после шага k3s: переключить `DB_HOST` приложения и дождаться `/readyz` = 200, затем `Get-Date`
  4. записать RTO (t1 − t0) и RPO (lag) в REPORT §7
- [x] (2026-12-09, без Reachability Analyzer: `net-11` ноутбук, `net-12` probe-public = BLOCKED, `net-13` probe-app = CONNECTED) `db-11-db-unreachable`: Reachability Analyzer IGW → ENI БД:5432 = not reachable (см. net-12/13)
- [ ] `db-12-password-ci.png`: скриншот шага CI «Password policy (variant … min 13, symbol not required)» зелёный
- [ ] После последней сессии: `bash scripts/cleanup-db-snapshots.sh --delete` (снапшоты не удаляются через `terraform destroy`)

## Пробелы шагов 1–3 (снять в следующую живую сессию, вместе с шагом 4)

Это то, на что REPORT.md сейчас ссылается как TODO. Ничего из этого ещё не снято:

- [x] Скриншоты 2026-12-09 закоммичены (`255d0e5`): `net-06b-sg-list-console.png`, `net-06c-sg-db-inbound.png`,
  `net-09-resource-map.png`, `db-01-instances-console.png`, `db-02b-volumes-console.png`, `db-10-snapshots-console.png`,
  `db-11-s3-backups.png`, `sec-01-secrets-list.png`, `sec-02-kms.png`, `st-06-bucket.png`, `st-07-permissions-console.png`,
  `st-08-properties-console.png`, `st-09-lifecycle-console.png`, `ci-01-failed-ruff.png`, `ci-01b-failed-run-summary.png`,
  `ci-02-green.png`
- [ ] **`cost-01-lab-counter-2026-12-09.png`: скриншота счётчика расходов лабы среди файлов нет.** Если он есть, положи в `evidence/`;
  если нет, сними счётчик в начале следующей сессии
- [ ] `sec-02b-kms-rotation.txt`: на `sec-02-kms.png` не видно ротации. В сессии: `aws kms get-key-rotation-status --key-id alias/ci-aibol-amantai-2384`
- [ ] `sec-03-outputs-no-secrets.txt` (команда выше в разделе R8)
- [ ] `sec-04-no-iam-resources.txt`: можно снять **без облака**: `git grep -nE "resource \"aws_iam_" -- terraform/`
- [ ] `sec-05-labrole.png`: скриншот IAM → Roles → LabRole
- [ ] `st-03-public-denied.txt`, `st-04-http-denied.txt`, `st-05-versions.txt`: не сняты (`st-06`…`st-09` скриншоты есть)
- [ ] `db-14-unattended-upgrades.txt` (номер db-11 занят скриншотом бэкапов): на DB-ноде `systemctl status unattended-upgrades --no-pager; cat /etc/apt/apt.conf.d/20auto-upgrades` (в отчёте сейчас утверждение только по коду)
- [ ] `db-12-ssh-socket.txt`: **находка**: `ss -tulpn` в `db-03` показывает, что на DB-нодах слушает порт 22 (`ssh.socket` Ubuntu 24.04). SG и NACL его не пропускают, но лучше отключить в bootstrap (`systemctl disable --now ssh.socket ssh.service`) и переснять `ss -tulpn`
- [x] `ci-01-failed-ruff.png`, `ci-01b-failed-run-summary.png`, `ci-02-green.png`
- [ ] `db-13-check-password-api.txt` (шаг 4): `curl -sk -X POST https://<alb>/api/admin/check-password -H "content-type: application/json" -d '{"password":"Short1Abc"}'` → `ok: false`; с `StudentStartups2384` → `ok: true`
- [ ] Чистый замер `terraform apply` всей платформы (в сессии 3 apply шёл частями из-за исправлений, поэтому честного времени нет)

## Шаг 4: ECR + k3s + приложение (код готов, вживую не проверялся)

Все kubectl-команды выполняются на k3s-сервере через SSM: `aws ssm start-session --target $(terraform output -raw k3s_server_id)`,
затем `sudo -i`.
- [ ] `k8s-01-bootstrap.txt`: `tail -n 30 /var/log/campus-k3s-bootstrap.log` на сервере и на одном агенте (`bootstrap finished`)
- [ ] `k8s-02-nodes.txt`: `kubectl get nodes -o wide -L topology.kubernetes.io/zone`: 1 server + 2 agents, зоны 1a/1b, у сервера taint
  (`kubectl describe node <server> | grep Taints`)
- [ ] `k8s-03-system-pods.txt`: `kubectl get pods -A -o wide`: **ничего в Pending**, coredns/traefik/metrics-server Running
- [ ] `k8s-04-ecr.png` + `k8s-04-ecr-scan.txt`: репозиторий IMMUTABLE, scan on push: `aws ecr describe-image-scan-findings --repository-name ci-aibol-amantai-2384-app --image-id imageTag=<sha>`
- [ ] `k8s-05-deploy.txt`: вывод `deploy.sh <sha>` (rollout status OK)
- [ ] `k8s-06-workload.txt`: `kubectl -n campus get deploy,rs,pods,svc,ingress,hpa,pdb -o wide`: поды на агентах в **разных зонах**
- [ ] `k8s-07-pod-security.txt`: `kubectl -n campus get pod <pod> -o jsonpath='{.spec.securityContext}{.spec.containers[0].securityContext}'` + `kubectl -n campus exec <pod> -- id` (uid=10001)
- [ ] `k8s-08-secret.txt`: `kubectl -n campus get secret campus-app-secrets -o jsonpath='{.data}' | jq 'keys'` (только ключи, **без значений**), `kubectl -n campus exec <pod> -- ls -l /run/secrets/campus`
- [ ] `k8s-09-rollout-history.txt`: два деплоя (2 SHA) → `kubectl -n campus rollout history deploy/campus-app`, затем `rollback.sh` → снова history
- [ ] `k8s-10-bad-deploy-autorollback.txt`: деплой несуществующего тега (`deploy.sh doesnotexist`) → ImagePullBackOff → `ROLLOUT FAILED -> automatic rollback`, старые поды продолжают работать. Поставь `ROLLOUT_TIMEOUT=90s`, чтобы не ждать 5 минут
- [ ] `k8s-11-presigned.txt`: `curl -sk https://<alb>/api/items/<id>/attachment/url` → `curl -s -o /dev/null -w "%{http_code}" "<url>"` = 200; через 5+ минут тот же URL = 403 (`Request has expired`)
- [ ] `db-12-ssh-socket.txt`: `ss -tlnp | grep ':22' || echo "no ssh listener"` на DB-ноде и k3s-ноде (после фикса в bootstrap)

## Шаг 5: ALB + HTTPS + автоскейлинг + нагрузка (код готов, вживую не проверялся)

- [ ] `lb-01-target-health.txt`: `aws elbv2 describe-target-health --target-group-arn $(aws elbv2 describe-target-groups --names ci-aibol-amantai-2384-tg --query "TargetGroups[0].TargetGroupArn" --output text)` → оба агента `healthy`
- [ ] `lb-02-listeners.png`: EC2 → Load Balancers → `ci-aibol-amantai-2384-alb` → Listeners (80 redirect, 443 HTTPS + policy) и вкладка Network mapping (2 зоны)
- [ ] `lb-03-http-redirect.txt`: `curl -sI http://<alb-dns>/` → `301`, `Location: https://…`
- [ ] `lb-04-https.txt`: `curl -sk https://<alb-dns>/readyz` → 200; `curl -vk https://<alb-dns>/ 2>&1 | grep -E "SSL connection|subject|issuer|expire"` (TLS 1.3, self-signed)
- [ ] `lb-05-acm.png`: ACM → Certificates → импортированный сертификат (Type: Imported, домен = ALB DNS)
- [ ] `lb-06-scaling-policies.txt`: `aws autoscaling describe-policies --auto-scaling-group-name ci-aibol-amantai-2384-asg-k3s-agents` и `kubectl -n campus get hpa campus-app -o yaml | grep -A6 metrics`
- [ ] Нагрузочный тест (**клип 1–2 мин** + файлы), инструкция в `loadtest/README.md`:
  - [ ] `load-01-k6-*.txt/json`: k6 summary (p95, error rate)
  - [ ] `load-02-hpa-watch.txt` + **клип** `kubectl get hpa -w`: REPLICAS 2 → больше → обратно 2
  - [ ] `load-03-top.txt`: `kubectl top pods -n campus`
  - [ ] `load-04-nodes.txt` + `load-04-asg-activity.png`: новый агент от target tracking (если CPU > 60 %)
  - [ ] `load-05-dashboard.png`: CloudWatch dashboard за время теста (requests, p95, 5xx, CPU, pods)

## Шаг 6: CI/CD (код готов, деплой вживую не проверялся)

Перед сессией: GitHub → Settings → Secrets and variables → Actions:
- secrets `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN` (свежие из AWS Details);
- variable `DEPLOY_ENABLED=true`.

После destroy: `DEPLOY_ENABLED` удалить. **Скриншот настроек без значений** (видны только имена).
- [ ] `ci-03-secrets-names.png`: страница Actions secrets/variables (только имена)
- [ ] `ci-04-green-pipeline.png`: граф run'а: test, terraform, gitleaks, iac-scan → build → deploy, все зелёные
- [ ] `ci-05-trivy-gitleaks-logs.png`: логи шагов Trivy config / Trivy image (exit 0) и gitleaks (`no leaks found`)
- [ ] `ci-06-ecr-sha-tag.png`: ECR → `ci-aibol-amantai-2384-app` → Images: tag = полный git SHA, Scan status
- [ ] `ci-07-deploy-log.txt`: лог шага Deploy (SSM output: `rollout status … successfully rolled out`) + шаг Smoke (`smoke OK`)
- [ ] `ci-08-blocked-run.png`: run, остановленный гейтом. Например, временная ветка/PR с HIGH-находкой (контейнер с `privileged: true` в k8s/) → `iac-scan` красный, build/deploy skipped. **Ветку потом удалить, в main не мерджить**
- [ ] `ci-09-auto-rollback.png` + `.txt`: Run workflow → action=deploy, image_tag=`doesnotexist`, rollout_timeout=`90s` → ImagePullBackOff → `ROLLOUT FAILED -> automatic rollback`, run красный, `/info` показывает старый SHA
- [ ] `ci-10-manual-rollback.png`: Run workflow → action=rollback → `rollout history` до/после
- [ ] `ci-11-ssm-history.png`: Systems Manager → Run Command → Command history (команды CI)

## Шаг 6: мониторинг (код готов, вживую не проверялся)

- [ ] `mon-01-dashboard.png`: CloudWatch → Dashboards → `ci-aibol-amantai-2384`, время = нагрузочный тест (все 5 рядов)
- [ ] `mon-02-alarms.txt`: `aws cloudwatch describe-alarms --alarm-name-prefix ci-aibol-amantai-2384 --query "MetricAlarms[].[AlarmName,StateValue,Threshold]" --output table`
- [ ] `mon-03-alarm-fire-resolve.png` + клип: на сервере `kubectl -n campus delete hpa campus-app && kubectl -n campus scale deploy/campus-app --replicas=0` (HPA иначе сразу вернёт 2 пода), ждать ~3 мин → `unhealthy-targets` и `app-pods-ready-low` = ALARM → `/usr/local/lib/campus-k3s/deploy.sh <sha>` восстанавливает Deployment и HPA → OK. Скриншот истории alarm'а: ALARM → OK
- [ ] `mon-04-5xx-alarm.png` (по желанию): при 0 подах ALB отдаёт 503, `for i in $(seq 1 200); do curl -sk -o /dev/null https://<alb>/; done` → `5xx-per-minute` ALARM
- [ ] `mon-05-sns-email.png`: письмо ALARM/OK (если задан `TF_VAR_alert_email` и подписка подтверждена)
- [ ] `mon-06-log-groups.png`: CloudWatch → Log groups `/ci-aibol-amantai-2384/app` и `/cluster`: retention 14 days, KMS, streams по подам
- [ ] `mon-07-request-id-query.png`: `curl -sik https://<alb>/api/items | grep -i x-request-id` → Logs Insights → Saved queries → `follow-one-request-id` с этим id → строка запроса (pod, status, duration_ms)
- [ ] `mon-08-custom-metrics.txt`: `aws cloudwatch list-metrics --namespace CampusPlatform --query "Metrics[].MetricName" | sort -u` + на сервере `journalctl -u k8s-metrics -n 5`
- [ ] `mon-09-fluent-bit.txt`: `kubectl -n logging get ds,pods -o wide` (по поду на каждой ноде, Running)
- [ ] `cost-02-budget.txt`: `TF_VAR_alert_email=... terraform apply -var enable_budget=true` → либо бюджет создан (скриншот Budgets), либо AccessDenied → сохранить текст ошибки, отметить в REPORT §12/§13

## Следующие модули (будут дополнены)

- [ ] R8: только файлы на нодах (см. выше)
- [ ] Шаг 7: drills (failover БД, restore, отказ зоны/ноды, self-healing), RTO-замеры
- [ ] Шаг 8: cost, Well-Architected, чистый apply с таймингом
