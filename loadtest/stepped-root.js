// k6 stepped load test on GET / for ci-aibol-amantai-2384 (evidence for HPA/ASG).
// Steps: 0->30 VU (1m), 30->60 (1.5m), 60->120 (1.5m), hold 120 (2m), down (1m) = 7 min.
//   docker run --rm -v "$PWD/loadtest:/scripts" -e BASE_URL=https://<alb-dns> grafana/k6 run /scripts/stepped-root.js
// No sleep: the RTT from the laptop to us-east-1 (~0.3 s) already paces each VU.
import http from "k6/http";
import { check } from "k6";

const BASE = __ENV.BASE_URL;

export const options = {
  insecureSkipTLSVerify: true, // self-signed certificate on the ALB (ADR-006)
  stages: [
    { duration: "1m", target: 30 },
    { duration: "1m30s", target: 60 },
    { duration: "1m30s", target: 120 },
    { duration: "2m", target: 120 },
    { duration: "1m", target: 0 },
  ],
  thresholds: {
    http_req_failed: ["rate<0.01"],
    http_req_duration: ["p(95)<1500"],
  },
  summaryTrendStats: ["avg", "p(50)", "p(90)", "p(95)", "p(99)", "max"],
};

export default function () {
  const r = http.get(`${BASE}/`, { tags: { name: "root" } });
  check(r, { "root 200": (res) => res.status === 200 });
}
