// k6 load test for ci-aibol-amantai-2384 (variant traffic_pattern = steady).
// Profile: ramp up, then a long FLAT plateau (steady traffic), then ramp down.
// The plateau is high enough to push pod CPU over the HPA target (50 %) so
// the HPA adds pods; node CPU may then pass the ASG target (60 %).
//
//   BASE_URL=https://<alb-dns> VUS=40 PLATEAU=10m P95_MS=1200 k6 run steady.js
//   (self-signed certificate -> insecureSkipTLSVerify)
import http from "k6/http";
import { check, sleep } from "k6";

const BASE = __ENV.BASE_URL;
const VUS = parseInt(__ENV.VUS || "40");
const PLATEAU = __ENV.PLATEAU || "10m";
// p95 threshold in ms. Default 1200: the load comes from a laptop in Kazakhstan
// to us-east-1, and the network round trip alone adds a few hundred ms.
const P95_MS = parseInt(__ENV.P95_MS || "1200");

export const options = {
  insecureSkipTLSVerify: true,
  stages: [
    { duration: "2m", target: VUS }, // ramp up
    { duration: PLATEAU, target: VUS }, // steady plateau
    { duration: "2m", target: 0 }, // ramp down (watch HPA scale-down after 5 min)
  ],
  thresholds: {
    http_req_failed: ["rate<0.01"], // < 1 % errors
    http_req_duration: [`p(95)<${P95_MS}`], // p95 below P95_MS
  },
  summaryTrendStats: ["avg", "p(50)", "p(95)", "p(99)", "max"],
};

export default function () {
  // Mix (all public, no auth): list (DB read), password policy check, info.
  const r1 = http.get(`${BASE}/api/items`, { tags: { name: "list" } });
  check(r1, { "list 200": (r) => r.status === 200 });

  const r2 = http.post(
    `${BASE}/api/admin/check-password`,
    JSON.stringify({ password: "StudentStartups2384" }),
    { headers: { "Content-Type": "application/json" }, tags: { name: "check-password" } },
  );
  check(r2, { "check 200": (r) => r.status === 200 });

  const r3 = http.get(`${BASE}/info`, { tags: { name: "info" } });
  check(r3, { "info 200": (r) => r.status === 200 });

  sleep(0.2);
}
