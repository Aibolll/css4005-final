#!/usr/bin/env bash
# db-metrics.sh: every minute, publish PostgreSQL health metrics to CloudWatch
# (namespace CampusPlatform, dimensions Project + Role). Runs as postgres.
#   ReplicationLagSeconds  (replica) 0 when everything received is replayed, else
#                          seconds since the last replayed transaction
#   ReplicasStreaming      (primary) rows in pg_stat_replication with state=streaming
#   DataDiskUsedPercent    (both)    usage of /var/lib/postgresql (separate EBS disk)
# The role comes from pg_is_in_recovery(), so it follows a failover automatically.
set -euo pipefail
set -a
# shellcheck source=/dev/null
source /etc/campus-db/db.env
set +a

q() { psql -X -At -d postgres -c "$1"; }

if [[ "$(q 'select pg_is_in_recovery()')" == "t" ]]; then
  role=replica
  lag=$(q "select case when pg_last_wal_receive_lsn() = pg_last_wal_replay_lsn() then 0
                       else coalesce(extract(epoch from now() - pg_last_xact_replay_timestamp()), 0) end")
  metrics="MetricName=ReplicationLagSeconds,Value=${lag},Unit=Seconds"
else
  role=primary
  streaming=$(q "select count(*) from pg_stat_replication where state = 'streaming'")
  metrics="MetricName=ReplicasStreaming,Value=${streaming},Unit=Count"
fi
disk=$(df --output=pcent /var/lib/postgresql | tail -1 | tr -dc '0-9')

dims="Name=Project,Value=${PREFIX} Name=Role,Value=${role}"
# shellcheck disable=SC2086
aws cloudwatch put-metric-data --region "$AWS_REGION" --namespace CampusPlatform \
  --metric-data "${metrics},Dimensions=[{Name=Project,Value=${PREFIX}},{Name=Role,Value=${role}}]" \
                "MetricName=DataDiskUsedPercent,Value=${disk},Unit=Percent,Dimensions=[{Name=Project,Value=${PREFIX}},{Name=Role,Value=${role}}]"
echo "db-metrics: role=${role} ${metrics%%,Unit*} disk=${disk}% (${dims})"
