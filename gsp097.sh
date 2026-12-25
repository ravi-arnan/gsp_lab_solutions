#!/usr/bin/env bash
# GSP097 - Extract Entities Using the Cloud Natural Language API
#
#   bash gsp097.sh
#
# Checkpoint:
#   Task 1 (50 pts) - Create an API Key (key JSON untuk my-natlang-sa)
#   Task 2 (50 pts) - Make an Entity Analysis Request (result.json di gs://<PROJECT_ID>-nlp/)
#
# LAMA: < 1 menit.

set -euo pipefail

PROJECT_ID="${DEVSHELL_PROJECT_ID:-${GOOGLE_CLOUD_PROJECT:-$(gcloud config get-value core/project 2>/dev/null)}}"
[[ -n "$PROJECT_ID" ]] || { echo "Project belum di-set. Jalankan: gcloud config set project <ID>"; exit 1; }
export GOOGLE_CLOUD_PROJECT="$PROJECT_ID"

GCLOUD=(gcloud "--project=$PROJECT_ID")
SA_EMAIL="my-natlang-sa@${PROJECT_ID}.iam.gserviceaccount.com"
KEY_FILE="${HOME}/key.json"
BUCKET="gs://${PROJECT_ID}-nlp"
RESULT_FILE="result.json"
TEXT="Michelangelo Caravaggio, Italian painter, is known for 'The Calling of Saint Matthew'."

echo "Project        : $PROJECT_ID"
echo "Service Account: $SA_EMAIL"
echo "Bucket         : $BUCKET"

step() { echo; echo "=============================================================="; echo ">> $1"; echo "=============================================================="; }

# Aktifkan Natural Language API bila belum aktif (abaikan jika sudah aktif atau rate-limited)
"${GCLOUD[@]}" services enable language.googleapis.com --quiet 2>/dev/null || true

# ----------------------------------------------------------------- Task 1
step "Task 1: Verifikasi service account dan buat key JSON ($KEY_FILE)"
"${GCLOUD[@]}" iam service-accounts list --filter="email:my-natlang-sa@"

if [[ -s "$KEY_FILE" ]] && grep -q "\"project_id\": \"${PROJECT_ID}\"" "$KEY_FILE" 2>/dev/null; then
  echo "Key untuk $SA_EMAIL sudah ada di $KEY_FILE, dilewat."
else
  "${GCLOUD[@]}" iam service-accounts keys create "$KEY_FILE" \
    --iam-account="$SA_EMAIL"
fi
export GOOGLE_APPLICATION_CREDENTIALS="$KEY_FILE"

# ----------------------------------------------------------------- Task 2
step "Task 2: Analisis entitas dan upload $RESULT_FILE ke $BUCKET"
"${GCLOUD[@]}" ml language analyze-entities --content="$TEXT" > "$RESULT_FILE"
cat "$RESULT_FILE"

if ! "${GCLOUD[@]}" storage buckets describe "$BUCKET" >/dev/null 2>&1; then
  echo "Bucket $BUCKET belum ditemukan, membuat bucket..."
  "${GCLOUD[@]}" storage buckets create "$BUCKET" --quiet
fi

"${GCLOUD[@]}" storage cp "$RESULT_FILE" "${BUCKET}/result.json"

cat <<EOF

==============================================================
SELESAI! Klik Check my progress untuk verifikasi:
  1. Create an API Key              (Task 1, 50 pts)
  2. Make an Entity Analysis Request (Task 2, 50 pts)
==============================================================
EOF
