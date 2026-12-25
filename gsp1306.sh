#!/usr/bin/env bash
# GSP1306 - Retrieving Credentials from Secret Manager with Spring Boot
#
#   bash gsp1306.sh
#   REGION=us-east4 bash gsp1306.sh
#
# Checkpoint:
#   Task 1 (25 pts) - Create a new Spring Boot REST service
#   Task 2 (25 pts) - Configure a secret in Secret Manager
#   Task 3 (25 pts) - Update the app to use the secret greeting
#   Task 4 (25 pts) - Deploy the app to Cloud Run
#
# LAMA: ~5-8 menit (download dependency Maven, dua kali start lokal, buildpack Cloud Run).

set -euo pipefail
export CLOUDSDK_CORE_DISABLE_PROMPTS=1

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

ask REGION "us-east4" "Region Cloud Run (cocokkan dengan panel lab)"

GCLOUD=(gcloud "--project=$PROJECT_ID")
APP_DIR="${HOME}/hello-secret-manager"
ZIP_FILE="${HOME}/hello-secret-manager.zip"
CTRL_FILE="${APP_DIR}/src/main/java/com/example/HelloSecretManager/HelloSecretManagerController.java"
PROPS_FILE="${APP_DIR}/src/main/resources/application.properties"
POM_FILE="${APP_DIR}/pom.xml"
RUN_SA="hello-secret-manager-run-sa@${PROJECT_ID}.iam.gserviceaccount.com"
BUCKET="gs://${PROJECT_ID}"

if [[ -d /usr/lib/jvm/java-21-openjdk-amd64 ]]; then
  export JAVA_HOME=/usr/lib/jvm/java-21-openjdk-amd64
else
  JAVA21_DIR="$(find /usr/lib/jvm -maxdepth 1 -type d -name 'java-21-*' 2>/dev/null | head -n1 || true)"
  [[ -n "$JAVA21_DIR" ]] && export JAVA_HOME="$JAVA21_DIR"
fi

echo "Project  : $PROJECT_ID"
echo "Region   : $REGION"
echo "App dir  : $APP_DIR"
echo "JAVA_HOME: ${JAVA_HOME:-<default>}"

step() { echo; echo "=============================================================="; echo ">> $1"; echo "=============================================================="; }

run_and_verify() {
  local log_file="$1"
  local expected="$2"
  local pid=""
  local body=""
  local ok=0

  echo "Menjalankan Spring Boot di background (log: $log_file)..."
  ./mvnw -DskipTests spring-boot:run >"$log_file" 2>&1 &
  pid=$!

  for i in $(seq 1 150); do
    if ! kill -0 "$pid" 2>/dev/null; then
      echo "Proses Maven berhenti lebih awal. 30 baris terakhir log:"
      tail -n 30 "$log_file" || true
      exit 1
    fi
    if body="$(curl -sf --max-time 2 http://localhost:8080/ 2>/dev/null)"; then
      echo "Respons dari http://localhost:8080/ (percobaan $i): $body"
      if [[ "$body" == "$expected" ]]; then
        ok=1
        break
      fi
      echo "PERINGATAN: respons berbeda dari harapan ('$expected')."
      ok=1
      break
    fi
    sleep 2
  done

  # Hentikan Maven wrapper dan child process JVM secara bersih
  pkill -P "$pid" 2>/dev/null || true
  kill "$pid" 2>/dev/null || true
  pkill -f "HelloSecretManagerApplication" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true

  for _ in $(seq 1 15); do
    if ! curl -sf --max-time 1 http://localhost:8080/ >/dev/null 2>&1; then
      break
    fi
    sleep 1
  done

  if [[ "$ok" -ne 1 ]]; then
    echo "Timeout menunggu http://localhost:8080/. 30 baris terakhir log:"
    tail -n 30 "$log_file" || true
    exit 1
  fi
}

# ----------------------------------------------------------------- Task 1
step "Task 1: Buat project Spring Boot dan uji REST service"
curl -sSfL https://start.spring.io/starter.zip \
  -d type=maven-project \
  -d packaging=jar \
  -d bootVersion=4.0.1 \
  -d dependencies=web,cloud-gcp \
  -d javaVersion=21 \
  -d name=HelloSecretManager \
  -d artifactId=HelloSecretManager \
  -o "$ZIP_FILE"

rm -rf "$APP_DIR"
unzip -q -o -d "$APP_DIR" "$ZIP_FILE"
cd "$APP_DIR"

cat > "$CTRL_FILE" <<'EOF'
package com.example.HelloSecretManager;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
public class HelloSecretManagerController {
    String greeting = "Hi";

    @GetMapping("/")
    public String hello() {
        return greeting + " World!";
    }
}
EOF

run_and_verify "${APP_DIR}/verify_response.txt" "Hi World!"

"${GCLOUD[@]}" storage cp "${APP_DIR}/verify_response.txt" "${BUCKET}/"
"${GCLOUD[@]}" storage cp "${POM_FILE}" "${BUCKET}/"

# ----------------------------------------------------------------- Task 2
step "Task 2: Aktifkan Secret Manager API dan buat secret greeting"
"${GCLOUD[@]}" services enable secretmanager.googleapis.com --quiet

if "${GCLOUD[@]}" secrets describe greeting >/dev/null 2>&1; then
  echo "Secret greeting sudah ada, menambahkan versi baru 'Hello' untuk pengujian Task 3..."
  echo -n "Hello" | "${GCLOUD[@]}" secrets versions add greeting --data-file=-
else
  echo -n "Hello" | "${GCLOUD[@]}" secrets create greeting --data-file=-
fi
"${GCLOUD[@]}" secrets list

# ----------------------------------------------------------------- Task 3
step "Task 3: Perbarui aplikasi agar membaca secret greeting"
python3 - "$POM_FILE" <<'PY'
import re
import sys

path = sys.argv[1]
with open(path, "r", encoding="utf-8") as f:
    content = f.read()

if "spring-cloud-gcp-starter-secretmanager" not in content:
    anchor = "<artifactId>spring-cloud-gcp-starter</artifactId>\n\t\t</dependency>"
    addition = (
        anchor
        + "\n\t\t<dependency>\n"
        + "\t\t\t<groupId>com.google.cloud</groupId>\n"
        + "\t\t\t<artifactId>spring-cloud-gcp-starter-secretmanager</artifactId>\n"
        + "\t\t</dependency>"
    )
    if anchor in content:
        content = content.replace(anchor, addition, 1)
    else:
        m = re.search(
            r"(<artifactId>spring-cloud-gcp-starter</artifactId>\s*</dependency>)",
            content,
        )
        if not m:
            raise SystemExit("Anchor spring-cloud-gcp-starter tidak ditemukan di pom.xml")
        addition = (
            m.group(1)
            + "\n        <dependency>\n"
            + "            <groupId>com.google.cloud</groupId>\n"
            + "            <artifactId>spring-cloud-gcp-starter-secretmanager</artifactId>\n"
            + "        </dependency>"
        )
        content = content.replace(m.group(1), addition, 1)

    with open(path, "w", encoding="utf-8") as f:
        f.write(content)
PY

grep -q '^spring.config.import=sm://' "$PROPS_FILE" || echo 'spring.config.import=sm://' >> "$PROPS_FILE"

cat > "$CTRL_FILE" <<'EOF'
package com.example.HelloSecretManager;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
public class HelloSecretManagerController {
    @Value("${sm://greeting}")
    String greeting;

    @GetMapping("/")
    public String hello() {
        return greeting + " World!";
    }
}
EOF

run_and_verify "${APP_DIR}/verify_test_response.txt" "Hello World!"

"${GCLOUD[@]}" storage cp "${APP_DIR}/verify_test_response.txt" "${BUCKET}/"
"${GCLOUD[@]}" storage cp "${CTRL_FILE}" "${BUCKET}/"

# ----------------------------------------------------------------- Task 4
step "Task 4: Deploy aplikasi ke Cloud Run"
"${GCLOUD[@]}" services enable run.googleapis.com cloudbuild.googleapis.com --quiet

grep -q '^server.port=' "$PROPS_FILE" || echo 'server.port=${PORT:8080}' >> "$PROPS_FILE"

cat > "${APP_DIR}/project.toml" <<'EOF'
[[build.env]]
name = "GOOGLE_RUNTIME_VERSION"
value = "21"
EOF

"${GCLOUD[@]}" projects add-iam-policy-binding "$PROJECT_ID" \
  --member="serviceAccount:${RUN_SA}" \
  --role="roles/secretmanager.secretAccessor" \
  --condition=None >/dev/null

echo -n "Greetings" | "${GCLOUD[@]}" secrets versions add greeting --data-file=-

cd "$APP_DIR"
"${GCLOUD[@]}" run deploy hello-secret-manager \
  --region="$REGION" \
  --allow-unauthenticated \
  --service-account="$RUN_SA" \
  --source . \
  --quiet

SERVICE_URL="$("${GCLOUD[@]}" run services describe hello-secret-manager \
  --region="$REGION" \
  --format='value(status.url)')"
echo "URL aplikasi Cloud Run: $SERVICE_URL"
echo "Respons dari $SERVICE_URL:"
curl -sS --max-time 15 "$SERVICE_URL" || echo "(gagal menghubungi URL, cek manual di browser)"
echo

cat <<EOF

==============================================================
SELESAI! Klik Check my progress untuk verifikasi:
  1. Create a new Spring Boot REST service       (Task 1, 25 pts)
  2. Configure a secret in Secret Manager        (Task 2, 25 pts)
  3. Update the app to use the secret greeting   (Task 3, 25 pts)
  4. Deploy the app to Cloud Run                 (Task 4, 25 pts)
==============================================================
EOF
