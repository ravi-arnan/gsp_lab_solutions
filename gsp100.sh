#!/usr/bin/env bash
# GSP100 - Deploy an Application to Google Kubernetes Engine
#
# PENTING: script ini DUA FASE, jangan digabung.
#   Task 5 menghapus cluster lab-cluster. Pastikan checkpoint Task 2 dan Task 4
#   sudah hijau dulu sebelum menjalankan fase delete.
#
#   1) bash gsp100.sh create   (default bila tanpa argumen -> Task 1-4)
#   2) klik Check my progress untuk 3 checkpoint pertama sampai hijau
#   3) bash gsp100.sh delete   (atau PHASE=delete bash gsp100.sh -> Task 5)
#
# Checkpoint:
#   Task 2 (25 pts) - Create a GKE cluster (lab-cluster)
#   Task 4 (25 pts) - Create a new Deployment: hello-server
#   Task 4 (25 pts) - Create a Kubernetes Service (hello-server, LoadBalancer:8080)
#   Task 5 (25 pts) - Delete the cluster (lab-cluster)
#
# LAMA: ~5-7 menit (fase create) + ~3-5 menit (fase delete).

set -euo pipefail

PROJECT_ID="${DEVSHELL_PROJECT_ID:-${GOOGLE_CLOUD_PROJECT:-$(gcloud config get-value project 2>/dev/null)}}"
[[ -n "$PROJECT_ID" ]] || { echo "Project belum di-set. Jalankan: gcloud config set project <ID>"; exit 1; }

ask() {
  local _cur="${!1:-}"
  if [[ -n "$_cur" ]]; then echo "$1 = $_cur (dari env)"; return; fi
  if [[ -t 0 ]]; then
    local _v
    read -rp "$3 [$2]: " _v
    printf -v "$1" '%s' "${_v:-$2}"
  else
    printf -v "$1" '%s' "$2"
  fi
  echo "$1 = ${!1}"
}

DEFAULT_ZONE="$(gcloud config get-value compute/zone 2>/dev/null || true)"
[[ -z "$DEFAULT_ZONE" ]] && DEFAULT_ZONE="us-central1-a"

ask ZONE "$DEFAULT_ZONE" "Zone (cocokkan dengan panel lab)"
REGION="${ZONE%-*}"

PHASE="${PHASE:-${1:-create}}"
case "$PHASE" in
  create|delete) ;;
  *)
    echo "Pakai: bash gsp100.sh create   (Task 1-4, default)"
    echo "       bash gsp100.sh delete   (Task 5, jalankan SETELAH checkpoint Task 2 & 4 hijau)"
    exit 1
    ;;
esac

GCLOUD=(gcloud "--project=$PROJECT_ID")
CLUSTER="lab-cluster"
DEPLOYMENT="hello-server"
IMAGE="gcr.io/google-samples/hello-app:1.0"

echo "Project: $PROJECT_ID"
echo "Region : $REGION"
echo "Zone   : $ZONE"
echo "Cluster: $CLUSTER"
echo "Fase   : $PHASE"

step() { echo; echo "=============================================================="; echo ">> $1"; echo "=============================================================="; }

# ================================================================== CREATE
if [[ "$PHASE" == "create" ]]; then

  # ----------------------------------------------------------------- Task 1
  step "Task 1: Set default compute region ($REGION) dan zone ($ZONE)"
  gcloud config set project "$PROJECT_ID" >/dev/null
  gcloud config set compute/region "$REGION"
  gcloud config set compute/zone "$ZONE"

  # ----------------------------------------------------------------- Task 2
  step "Task 2: Buat GKE cluster $CLUSTER (checkpoint 1)"
  if "${GCLOUD[@]}" container clusters describe "$CLUSTER" --zone="$ZONE" >/dev/null 2>&1; then
    echo "Cluster $CLUSTER sudah ada di $ZONE, dilewat."
  else
    "${GCLOUD[@]}" container clusters create "$CLUSTER" \
      --machine-type=e2-medium \
      --zone="$ZONE" \
      --quiet
  fi

  # ----------------------------------------------------------------- Task 3
  step "Task 3: Ambil authentication credentials untuk $CLUSTER"
  "${GCLOUD[@]}" container clusters get-credentials "$CLUSTER" --zone="$ZONE"

  # ----------------------------------------------------------------- Task 4a
  step "Task 4a: Deploy $DEPLOYMENT (checkpoint 2)"
  if kubectl get deployment "$DEPLOYMENT" >/dev/null 2>&1; then
    echo "Deployment $DEPLOYMENT sudah ada, dilewat."
  else
    kubectl create deployment "$DEPLOYMENT" --image="$IMAGE"
  fi
  kubectl rollout status "deployment/$DEPLOYMENT" --timeout=180s

  # ----------------------------------------------------------------- Task 4b
  step "Task 4b: Expose service $DEPLOYMENT sebagai LoadBalancer:8080 (checkpoint 3)"
  if kubectl get service "$DEPLOYMENT" >/dev/null 2>&1; then
    echo "Service $DEPLOYMENT sudah ada, dilewat."
  else
    kubectl expose deployment "$DEPLOYMENT" --type=LoadBalancer --port 8080
  fi

  EXTERNAL_IP=""
  for i in $(seq 1 36); do
    EXTERNAL_IP="$(kubectl get service "$DEPLOYMENT" -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)"
    if [[ -n "$EXTERNAL_IP" ]]; then
      echo "External IP tersedia: $EXTERNAL_IP"
      break
    fi
    echo "Menunggu External IP untuk service $DEPLOYMENT... ($i/36)"
    sleep 5
  done

  kubectl get service "$DEPLOYMENT"
  if [[ -n "$EXTERNAL_IP" ]]; then
    echo "Verifikasi endpoint http://${EXTERNAL_IP}:8080 :"
    curl -sS --max-time 10 "http://${EXTERNAL_IP}:8080" || echo "(endpoint masih warming up, bisa dicek manual di browser)"
  fi

  cat <<EOF

==============================================================
BERHENTI DI SINI.

Klik Check my progress untuk 3 checkpoint berikut sampai hijau:
  1. Create a GKE cluster                  (Task 2, 25 pts)
  2. Create a new Deployment: hello-server (Task 4, 25 pts)
  3. Create a Kubernetes Service           (Task 4, 25 pts)

Jangan jalankan fase delete sebelum ketiganya hijau.
Setelah hijau, jalankan Task 5 dengan salah satu cara:
  bash gsp100.sh delete
  # atau via one-liner:
  curl -sL https://raw.githubusercontent.com/ravi-arnan/gsp_lab_solutions/main/gsp100.sh | PHASE=delete ZONE=$ZONE bash
  # atau langsung:
  gcloud --project=$PROJECT_ID container clusters delete $CLUSTER --zone=$ZONE -q
==============================================================
EOF

# ================================================================== DELETE
else

  # ----------------------------------------------------------------- Task 5
  step "Task 5: Hapus GKE cluster $CLUSTER (checkpoint 4)"
  if "${GCLOUD[@]}" container clusters describe "$CLUSTER" --zone="$ZONE" >/dev/null 2>&1; then
    "${GCLOUD[@]}" container clusters delete "$CLUSTER" --zone="$ZONE" --quiet
  else
    echo "Cluster $CLUSTER di $ZONE sudah tidak ada, dilewat."
  fi

  cat <<EOF

==============================================================
SELESAI! Klik Check my progress untuk verifikasi:
  Task 5 - Delete the cluster ($CLUSTER, 25 pts)
==============================================================
EOF
fi
