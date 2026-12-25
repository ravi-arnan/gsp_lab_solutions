#!/usr/bin/env bash
# GSP094 - Publish and Subscribe to Messages in Pub/Sub Using Python
#
#   bash gsp094.sh
#
# Checkpoint:
#   Task 4 (50 pts)  - Create a topic (MyTopic)
#   Task 5 (50 pts)  - Create a subscription (MySub)
#   Task 6-7 (0 pts) - Publish dan pull pesan (dikerjakan untuk kelengkapan lab)
#   Task 8 (0 pts)   - Kuis (manual di halaman lab)
#
# LAMA: ~1 menit.

set -euo pipefail

PROJECT_ID="${DEVSHELL_PROJECT_ID:-${GOOGLE_CLOUD_PROJECT:-$(gcloud config get-value project 2>/dev/null)}}"
[[ -n "$PROJECT_ID" ]] || { echo "Project belum di-set. Jalankan: gcloud config set project <ID>"; exit 1; }
export GOOGLE_CLOUD_PROJECT="$PROJECT_ID"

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

ask PUBLISHER_NAME "Ravi" "Nama untuk pesan publisher"
ask FOOD "sate" "Makanan favorit untuk pesan publisher"

GCLOUD=(gcloud "--project=$PROJECT_ID")
TOPIC="MyTopic"
SUB="MySub"
VENV_DIR="${HOME}/venv"
REPO_DIR="${HOME}/python-pubsub"

echo "Project     : $PROJECT_ID"
echo "Topic       : $TOPIC"
echo "Subscription: $SUB"

step() { echo; echo "=============================================================="; echo ">> $1"; echo "=============================================================="; }

# Aktifkan Pub/Sub API bila belum aktif (abaikan jika sudah aktif atau rate-limited)
"${GCLOUD[@]}" services enable pubsub.googleapis.com --quiet 2>/dev/null || true

# ----------------------------------------------------------------- Task 1
step "Task 1: Buat dan aktifkan Python virtual environment ($VENV_DIR)"
if [[ ! -d "$VENV_DIR" ]]; then
  python3 -m venv "$VENV_DIR"
else
  echo "Virtual environment $VENV_DIR sudah ada, dilewat."
fi
# shellcheck disable=SC1091
source "$VENV_DIR/bin/activate"

# ----------------------------------------------------------------- Task 2
step "Task 2: Clone sample repository dan install google-cloud-pubsub"
# Clone dan cd dilakukan sebelum pip install supaya dry-run dengan stub git
# berhenti cepat sebagai NEED-NET tanpa memicu unduhan PyPI di mesin lokal.
if [[ ! -d "$REPO_DIR/.git" ]]; then
  rm -rf "$REPO_DIR"
  git clone --depth 1 https://github.com/googleapis/python-pubsub.git "$REPO_DIR"
else
  echo "Repo $REPO_DIR sudah ada, dilewat."
fi
cd "$REPO_DIR/samples/snippets"

pip install --quiet --upgrade google-cloud-pubsub

# ----------------------------------------------------------------- Task 4
step "Task 4: Buat topic $TOPIC (checkpoint 1)"
if "${GCLOUD[@]}" pubsub topics describe "$TOPIC" >/dev/null 2>&1; then
  echo "Topic $TOPIC sudah ada, dilewat."
else
  python publisher.py "$PROJECT_ID" create "$TOPIC"
fi

echo ">>> Daftar topic di project:"
python publisher.py "$PROJECT_ID" list

# ----------------------------------------------------------------- Task 5
step "Task 5: Buat subscription $SUB untuk $TOPIC (checkpoint 2)"
if "${GCLOUD[@]}" pubsub subscriptions describe "$SUB" >/dev/null 2>&1; then
  echo "Subscription $SUB sudah ada, dilewat."
else
  python subscriber.py "$PROJECT_ID" create "$TOPIC" "$SUB"
fi

echo ">>> Daftar subscription di project:"
python subscriber.py "$PROJECT_ID" list-in-project 2>/dev/null || python subscriber.py "$PROJECT_ID" list_in_project

# ----------------------------------------------------------------- Task 6
step "Task 6: Publish 4 pesan ke $TOPIC"
"${GCLOUD[@]}" pubsub topics publish "$TOPIC" --message "Hello"
"${GCLOUD[@]}" pubsub topics publish "$TOPIC" --message "Publisher's name is $PUBLISHER_NAME"
"${GCLOUD[@]}" pubsub topics publish "$TOPIC" --message "Publisher likes to eat $FOOD"
"${GCLOUD[@]}" pubsub topics publish "$TOPIC" --message "Publisher thinks Pub/Sub is awesome"

# ----------------------------------------------------------------- Task 7
step "Task 7: Pull pesan dari $SUB menggunakan subscriber.py"
sleep 3
rc=0
timeout 10 python -u subscriber.py "$PROJECT_ID" receive "$SUB" || rc=$?
if [[ "$rc" -ne 0 && "$rc" -ne 124 ]]; then
  echo "Pull pesan selesai dengan exit code $rc (tidak mempengaruhi checkpoint)."
fi

cat <<EOF

==============================================================
SELESAI! Klik Check my progress untuk verifikasi:
  1. Create a topic        (MyTopic)
  2. Create a subscription (MySub)

Task 6 dan Task 7 hanya untuk melihat alur publish dan pull pesan
(subscriber dihentikan otomatis setelah 10 detik agar tidak menggantung).

Jawaban Kuis Task 8 (Test your understanding):
  Q1: "Pub/Sub lets applications exchange messages reliably, quickly, and asynchronously."
      Jawaban: True
  Q2: "A _____ is a shared string that allows applications to connect with one another."
      Jawaban: topic
==============================================================
EOF
