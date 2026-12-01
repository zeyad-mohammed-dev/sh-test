# دليل الـ DevOps لمشروع Shopora

الدليل ده هو الخطة اللي هتمشي عليها في الأسبوع الأخير.
كل جزء فيه: الفكرة، الملفات اللي اتكتبت، الأوامر بالترتيب، وإزاي تشرحه في المناقشة.

الأدوات: GitHub Actions للـ CI/CD، و Kubernetes، و Terraform، و Ansible، و Prometheus و Grafana، و Nginx، و Docker.

---

## 0. اقرأ ده الأول (الأمانة)

كل الملفات اتكتبت واتفحصت بأدوات فحص، **بس ماتجربتش على AWS ولا على GitHub Actions ولا على Kubernetes حقيقي**، لأن مفيش عندي حساب ولا Docker.

| اتفحص بـ | النتيجة |
|---|---|
| ملف الـ workflow بتاع GitHub Actions | سليم (actionlint، ومعاه فحص shellcheck للأوامر اللي جواه) |
| Kubernetes manifests (38 resource) | سليمة على schema بتاع Kubernetes 1.31 (kubeconform) |
| Prometheus: الـ alerts والـ 15 query بتاعة الـ dashboard | سليمة (promtool) |
| الـ ServiceMonitor والـ PrometheusRule | سليمين على schema الـ CRD |
| Ansible (4 playbooks) | syntax-check و ansible-lint بدون أخطاء |
| Terraform | الصياغة والتنسيق سليمين، وكل reference له تعريف (28 resource). **terraform validate و plan ماجربتهمش** (محتاجين الإنترنت) |
| scripts (deploy و rollback و smoke-test) | shellcheck + اتجربوا بـ kubectl وهمي وسيرفر وهمي |

يعني **متوقع تقابل أخطاء صغيرة** في أول تشغيل (اسم، صلاحية، version). ده عادي في DevOps. ابعتلي الـ error كامل وأصلحه.

---

## 1. الصورة الكبيرة

```
Developer ── git push ──► GitHub repo
                              │
                              │  GitHub Actions (.github/workflows/ci-cd.yml)
                              │   1) Test        : 6 services، ومعاها Mongo و Redis و Postgres
                              │   2) Validate    : Compose و Kubernetes files و scripts
                              │   3) Build + Push: 13 image ──► GHCR (الـ tag = رقم الـ commit)
                              │   4) Deploy      : شغّال على runner جوه سيرفر AWS
                              │         └─ لو فشل: Rollback أوتوماتيك
                              ▼
Customer ──► ALB (ELB) ──► EC2 (Kubernetes k3s)
                              │  ┌─ Nginx (frontend) ──► gateway ──► باقي الـ services
                              │  ├─ MongoDB, Redis (جوه الـ cluster)
                              │  ├─ HPA: بيزوّد الـ pods لوحده
                              │  ├─ Prometheus + Grafana
                              │  └─ GitHub runner (بيعمل الـ deploy)
                              ├──► RDS PostgreSQL  (الطلبات)
                              └──► S3              (صور المنتجات)

Terraform بيبني AWS.  Ansible بيجهّز السيرفر.
```

### الـ 9 deliverables وأماكنهم

| # | المطلوب | فين في المشروع |
|---|---|---|
| 1 | Dockerized microservices | src/*/Dockerfile و compose.yaml (شرحه في DOCKER_GUIDE.md) |
| 2 | CI/CD pipelines | .github/workflows/ci-cd.yml و scripts/deploy.sh |
| 3 | Kubernetes + auto-scaling | k8s/ (الـ HPA في ملفات k8s/apps/) |
| 4 | Ansible | ansible/ |
| 5 | Prometheus dashboards | monitoring/ |
| 6 | Nginx reverse proxy | src/frontend/nginx.conf |
| 7 | Terraform: EC2 و RDS و S3 و ELB | terraform/ |
| 8 | Automated rollback | scripts/rollback.sh + خطوة Rollback في الـ workflow + RollingUpdate في الـ manifests |
| 9 | Git repository | الـ repo كله |

### ليه k3s مش EKS؟

- k3s هو Kubernetes حقيقي بس خفيف، وبيتثبت بأمر واحد على سيرفر واحد.
- EKS (الـ Kubernetes المُدار من AWS) أغلى (حوالي 70 دولار في الشهر للـ control plane بس) ومعقد في الإعداد.
- المانيفستات اللي في k8s/ بتشتغل على EKS من غير تغيير. لو عايزين EKS بدل k3s، اللي بيتغير هو Terraform والـ runner بس.

### إيه اللي اتغيّر عن الـ workflow بتاعكم

الـ workflow اللي عملتوه كان بداية كويسة (tests و build و push لـ GHCR). اللي اتضاف:

| قبل | بعد | ليه |
|---|---|---|
| tests لـ paymentservice و authservice بس | tests لـ 6 services (matrix) ومعاهم Postgres | كل الـ 169 اختبار بيشتغلوا، والـ 6 بيتجرّبوا في نفس الوقت |
| tag واحد: latest | tag برقم الـ commit + latest | Kubernetes لازم يعرف نسخة محددة. من غير tag متغيّر مفيش rollback مضبوط، ولا يعرف إن فيه نسخة جديدة |
| docker compose build ثم tag ثم push (واحدة واحدة) | matrix: 13 build بالتوازي مع cache | أسرع بكتير |
| مفيش deploy | job للـ deploy على Kubernetes + smoke test | ده الـ CD |
| مفيش rollback | rollback أوتوماتيك لو فشل | مطلوب في المشروع |
| مفيش فحص لملفات Kubernetes | validate: compose و kubeconform و shellcheck | بيمسك الأخطاء قبل الـ deploy |

---

## 2. التجهيزات

### حسابات
- AWS (عندك).
- GitHub (للكود، وللـ Actions، وللـ images على GHCR). مفيش محتاج Docker Hub.

### أدوات على جهازك
- Git و Docker Desktop.
- AWS CLI، وجرّب إنه شغال:

```bash
aws configure                 # اكتب Access Key و Secret و region (eu-central-1)
aws sts get-caller-identity   # لازم يرجّع رقم الحساب
```

- Terraform (نسخة 1.5 أو أحدث).
- Ansible و kubectl.
- مفتاح SSH:

```bash
ssh-keygen -t ed25519         # اضغط Enter على كل الأسئلة
```

**لو جهازك Windows:** Ansible مبيشتغلش على Windows مباشرة. استخدم WSL2 (Ubuntu) وشغّل Terraform و Ansible و kubectl من جواه.

### التكلفة (تقريبية، راجع AWS Pricing)

سيرفر واحد (t3.large) و RDS و ALB لو سايبهم شغالين بيكلّفوا حوالي 4 دولار في اليوم.

- ابني قبل ما تشتغل، وامسح بعد ما تخلّص (terraform destroy).
- اعمل AWS Budget بحد 30 دولار ينبهك بالإيميل.
- الـ GitHub Actions على الـ runners بتاعة GitHub مجانية في الـ repo العام، ولها حصة شهرية في الـ private.

---

## 3. الخطوة 1: جرّب Docker على جهازك وارفع الكود

ده أهم يوم لأن كل حاجة بعد كده معتمدة على إن الـ Images تتبني.

```bash
cp .env.example .env          # غيّر الأسرار
docker compose up -d --build
```

افتح http://localhost:8080 وجرّب: تسجيل دخول الأدمن، إضافة category ومنتج، الشراء بالدفع التجريبي.

- لو build وقع (غالبًا Go أو .NET)، ابعتلي آخر 30 سطر من الـ error.
- بعد ما يشتغل ارفع الكود (لازم الـ branch اسمه main):

```bash
git init
git add .
git commit -m "Shopora"
git branch -M main
git remote add origin https://github.com/<اسمك>/shopora.git
git push -u origin main
```

ملفات الأسرار (.env و terraform.tfvars و k8s/secrets.env) مكتوبة في gitignore فمش هتترفع.

أول push هيشغّل الـ workflow. **هيفشل في الـ deploy** (لسه مفيش سيرفر)، وده عادي. المهم تتأكد إن الـ test والـ build والـ push اشتغلوا (هتلاقي الـ images في Packages على صفحة حسابك).

---

## 4. الخطوة 2: Terraform (يبني AWS)

### ملفات terraform/ وبتعمل إيه

| الملف | بيبني إيه |
|---|---|
| versions.tf | نسخة Terraform ومزوّد AWS والـ region |
| variables.tf | الإعدادات اللي بتغيّرها (IP بتاعك، باسورد الـ DB، حجم السيرفر) |
| network.tf | الـ security groups (الـ firewalls) |
| compute.tf | سيرفر EC2 واحد (Kubernetes) + صلاحية للكتابة في S3 |
| database.tf | RDS PostgreSQL |
| storage.tf | S3 bucket لصور المنتجات |
| loadbalancer.tf | الـ ALB (الـ ELB) |
| outputs.tf | العناوين اللي محتاجها، وبيكتب ملف الـ inventory بتاع Ansible |

### فكرة بسيطة عن Terraform

بتكتب الشكل اللي عايزه (الـ state المطلوب) وهو بيحسب الفرق عن اللي موجود وبيعمله. لو شغّلته تاني مفيش حاجة بتتكرر.

### الأوامر

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars
```

افتح terraform.tfvars وغيّر:

- my_ip_cidr: الـ IP بتاعك مع /32 (افتح https://checkip.amazonaws.com).
- db_password: باسورد للـ database (بدون @ أو / أو مسافات).

```bash
terraform init       # بينزّل المزوّدين
terraform plan       # بيعرض اللي هيتعمل (راجعه)
terraform apply      # اكتب yes. بياخد حوالي 10 إلى 15 دقيقة (الـ RDS هي الأبطأ)
terraform output     # العناوين
```

### اللي هتلاقيه بعد الـ apply

| Output | بتستخدمه في إيه |
|---|---|
| website_url | عنوان الموقع (PUBLIC_URL) |
| grafana_url | موقع Grafana |
| k8s_public_ip | عنوان السيرفر |
| database_url (حساس) | DATABASE_URL: terraform output -raw database_url |
| s3_bucket و s3_region | في ملف الأسرار |

كمان Terraform بيكتب ملف ansible/inventory.ini لوحده بعنوان السيرفر.

### نقاط للمناقشة

- **ليه الـ RDS في subnet group وبدون public access؟** عشان الـ database ما تتفتحش للإنترنت، السيرفر بتاع Kubernetes بس يقدر يتصل بيها (security group).
- **إزاي الـ pods بتكتب في S3 من غير مفاتيح؟** السيرفر ليه IAM role بصلاحية على الـ bucket بس، والـ pods بتاخد الصلاحية منه. ده أحسن من تخزين Access Keys.
- **ليه S3 مفتوح للقراءة؟** عشان المتصفح يعرض الصور. القراءة بس على فولدرين (products و categories)، ومفيش كتابة عامة.

---

## 5. الخطوة 3: Ansible (يجهّز السيرفر)

Terraform بيعمل السيرفر فاضي، و Ansible بيدخل عليه بـ SSH ويثبّت البرامج.

### فكرة بسيطة

مكتوب في ملفات YAML "السيرفر ده لازم يبقى فيه k3s و Prometheus ..."، و Ansible بيطبّقها، ولو شغّلته تاني مبيكررش اللي اتعمل.

### الملفات

| الملف | بيعمل إيه |
|---|---|
| 01-common.yml | أدوات أساسية (curl و git و envsubst ...) |
| 02-k3s.yml | يثبّت Kubernetes (k3s) و Helm، وينزّل ملف kubeconfig على جهازك |
| 03-monitoring.yml | يثبّت Prometheus و Grafana بـ Helm، ويطبّق الـ alerts والـ dashboard |
| 04-github-runner.yml | يثبّت الـ GitHub Actions runner على السيرفر (اللي بيعمل الـ deploy) |
| site.yml | بيشغّل الأربعة بالترتيب |

### إيه هو الـ self-hosted runner ولو سألوك ليه؟

- الـ workflow بيشتغل على سيرفرات GitHub (للـ test والـ build)، بس الـ deploy لازم يوصل لـ Kubernetes بتاعنا.
- الحل: برنامج صغير (runner) بيتثبّت على سيرفرنا وبيتصل بـ GitHub (من جوه لبره)، وبيستلم منه شغل الـ deploy.
- الفايدة: **مفيش بورت في الـ cluster بيتفتح للإنترنت**، ومفيش حاجة سرية بتتنقل خارج السيرفر.
- الـ runner بيعمل الـ deploy بس. الـ build بيحصل على سيرفرات GitHub.

### تجهيز الـ token بتاع الـ runner

1. افتح الـ repo على GitHub ثم Settings ثم Actions ثم Runners ثم New self-hosted runner.
2. اختار Linux. هتلاقي سطر فيه token:

```
./config.sh --url https://github.com/<user>/<repo> --token XXXXXXXXXXXX
```

3. انسخ الـ token ده بس (صالح لمدة ساعة، فجهّزه قبل الأمر على طول). **متشغّلش الأوامر اللي GitHub بيعرضها**، Ansible هيعملها.

### الأوامر

استنى دقيقة بعد terraform apply عشان السيرفر يقوم، وبعدين:

```bash
cd ../ansible
ansible all -m ping            # لازم يرد pong
GRAFANA_ADMIN_PASSWORD='باسورد-قوي' ansible-playbook site.yml \
  -e github_repo_url=https://github.com/<user>/<repo> \
  -e github_runner_token=<الـ token>
```

بياخد حوالي 15 دقيقة. بعدها روح Settings ثم Actions ثم Runners: لازم تلاقي runner اسمه shopora-k8s حالته Idle.

كمان اتعمل ملف ansible/out/kubeconfig-public.yaml لـ kubectl على جهازك:

```bash
export KUBECONFIG=$PWD/out/kubeconfig-public.yaml
kubectl get nodes              # لازم يظهر node واحد Ready
```

### ملاحظة أمان عن الـ runner

الـ self-hosted runner بينفّذ كود من الـ workflow. عشان كده:

- الـ job بتاع الـ deploy مكتوب إنه بيشتغل بس على push أو تشغيل يدوي على main (مش على pull requests).
- الأفضل يكون الـ repo **private**. لو public، من Settings ثم Actions ثم General خلّي "Fork pull request workflows" يطلب موافقة.

---

## 6. الخطوة 4: إعداد GitHub (الأسرار)

### أ. ملف الأسرار

```bash
cp k8s/secrets.example.env k8s/secrets.env
openssl rand -hex 32           # استخدمه لـ JWT_SECRET، وكرره لـ INTERNAL_API_KEY
cd terraform
terraform output -raw website_url     # PUBLIC_URL
terraform output -raw database_url    # DATABASE_URL
terraform output -raw s3_bucket       # S3_BUCKET
terraform output -raw s3_region       # S3_REGION
```

عدّل k8s/secrets.env بالقيم دي، وغيّر ADMIN_EMAIL و ADMIN_PASSWORD. (الملف ده مش هيتحط في Git.)

### ب. Token لقراءة الـ images من GHCR

الـ images على GHCR بتتعمل private. الـ cluster محتاج login عشان يسحبها.

1. GitHub ثم Settings (حسابك) ثم Developer settings ثم Personal access tokens ثم Tokens (classic) ثم Generate new token.
2. علّم صلاحية واحدة بس: read:packages.
3. انسخ الـ token.

### ج. ضيف 3 secrets في الـ repo

Settings ثم Secrets and variables ثم Actions ثم New repository secret:

| الاسم (لازم بالظبط) | القيمة |
|---|---|
| SHOPORA_SECRETS_ENV | **محتوى** ملف k8s/secrets.env كله (انسخه والصقه) |
| GHCR_PULL_USER | اسم مستخدم GitHub |
| GHCR_PULL_TOKEN | الـ token من الخطوة (ب) |

### د. صلاحيات الـ workflow

Settings ثم Actions ثم General ثم Workflow permissions: خليها Read and write permissions (عشان الـ workflow يرفع الـ images). الـ build job بيطلب `packages: write` في `.github/workflows/ci-cd.yml`. لو GHCR رجّع `permission_denied: write_package` مع إن الصلاحية دي موجودة، افتح إعدادات الـ package في GitHub Packages، ثم Manage Actions access، واسمح للـ repository ده بالوصول (أو اربط الـ package بالـ repository). صلاحية الـ workflow وحدها لا تكفي لو الـ package موجودة ومش مديّة الـ repository حق الكتابة.

### هـ. شغّل

أي push على main بيشغّل الـ pipeline. أو من تبويب Actions ثم "CI/CD ..." ثم Run workflow.

أول مرة هتاخد وقت (حوالي 15 إلى 25 دقيقة) لأنها بتبني 13 image. بعد كده أسرع بسبب الـ cache.

---

## 7. شرح الـ pipeline (ملف ci-cd.yml)

### الـ triggers

| الحدث | اللي بيحصل |
|---|---|
| pull request على main | test + validate + build (من غير push ولا deploy) |
| push على main | كل حاجة، لحد الـ deploy |
| Run workflow يدوي | بيسألك عن deploy_tag. لو سبته فاضي نفس الـ push. لو كتبت نسخة قديمة: بيعمل deploy ليها بس (الـ rollback اليدوي) |

### الـ jobs

| Job | بيعمل إيه |
|---|---|
| test | matrix من 6 services، كل واحد في job منفصل. GitHub بيشغّل جنب كل job: Mongo و Redis و Postgres. بيعمل npm ci ثم npm test |
| validate | docker compose config، و kubeconform على ملفات k8s/، و shellcheck على الـ scripts |
| build | matrix من 13 service. بيبني الـ image، ولو push بيرفعها على GHCR بـ tag برقم الـ commit + latest. بيستخدم cache |
| deploy | على الـ runner بتاعنا. بيكتب ملف الأسرار، وبيشغّل deploy.sh، ثم smoke test، ولو فشل: rollback.sh |

لو test أو validate فشل، الـ build والـ deploy مبيشتغلوش. ده معنى الـ CI: الكود الغلط ميوصلش.

### ليه الـ tag رقم الـ commit؟

- كل commit له image خاص بيه ومبيتغيرش (immutable).
- Kubernetes بيشوف إن الـ tag اتغير فيعمل rolling update.
- ونقدر نرجع لأي commit قديم بالظبط.

لو استخدمنا latest بس، Kubernetes مش هيعرف إن فيه نسخة جديدة، ومفيش rollback مضبوط.

### شرح scripts/deploy.sh

بيعمل بالترتيب:

1. يعمل namespace اسمه shopora.
2. يعمل Secret من ملف الأسرار، ويعمل login للـ GHCR (ghcr-pull)، ويطبّق ConfigMap.
3. يشغّل Mongo و Redis ويستنى لحد ما يبقوا جاهزين.
4. يشغّل كل الـ services (envsubst بيحط عنوان الـ image والنسخة في الملفات).
5. يستنى كل service لحد ما تبقى ready (rollout status).

الخطوة الخامسة هي اللي بتكتشف الـ release البايظة.

### أول دخول للموقع

افتح website_url وسجّل دخول بإيميل وباسورد الأدمن من ملف الأسرار، وضيف category ومنتجات من الـ Dashboard.

### نشر يدوي من جهازك (لو احتجته)

```bash
export KUBECONFIG=$PWD/ansible/out/kubeconfig-public.yaml
REGISTRY=ghcr.io/<اسمك-بحروف-صغيرة> IMAGE_TAG=<رقم-commit-كامل> SECRETS_FILE=k8s/secrets.env \
GHCR_USER=<اسمك> GHCR_TOKEN=<token> ./scripts/deploy.sh
```

---

## 8. شرح ملفات Kubernetes (k8s/)

### المفاهيم

| المفهوم | معناه |
|---|---|
| Pod | أصغر وحدة: container واحد (أو أكتر) شغال |
| Deployment | بيقول "عايز X نسخة من الـ pod ده"، وبيحدّثهم ويرجّعهم |
| Service | عنوان ثابت للـ pods (بالاسم) حتى لو الـ pods اتغيرت |
| ConfigMap | إعدادات مش سرية (عناوين الـ services) |
| Secret | الأسرار (باسوردات ومفاتيح) |
| PVC | طلب قرص لحفظ داتا الـ database |
| HPA | بيزوّد وينقّص عدد الـ pods حسب الحمل |
| Probes | فحوصات: readiness (جاهز يستقبل طلبات؟) و liveness (لسه عايش؟) |
| Namespace | فولدر منطقي جوه الـ cluster |

### الملفات

| الملف | فيه إيه |
|---|---|
| 00-namespace.yaml | الـ namespace اسمه shopora |
| 01-config.yaml | الـ ConfigMap: عناوين الـ services والخيارات |
| 10-databases.yaml | Mongo و Redis مع PVC لكل واحد |
| apps/*.yaml | ملف لكل service: Deployment + Service (+ HPA لو محتاج) |
| secrets.example.env | شكل ملف الأسرار |
| optional/postgres-local.yaml | Postgres جوه الـ cluster (للتجربة على جهازك بس) |

### شرح Deployment (مثال الـ gateway)

```yaml
spec:
  replicas: 1                    # عدد النسخ الابتدائي (الـ HPA بيغيّره)
  revisionHistoryLimit: 5        # بيحتفظ بآخر 5 نسخ علشان الـ rollback
  strategy:
    type: RollingUpdate
    rollingUpdate:
      maxSurge: 1                # يشغّل pod جديد الأول
      maxUnavailable: 0          # ومايوقفش القديم إلا لما الجديد يبقى ready
  template:
    spec:
      imagePullSecrets:
        - name: ghcr-pull        # الـ login بتاع GHCR
      containers:
        - name: gateway
          image: ${REGISTRY}/shopora-gateway:${IMAGE_TAG}
          envFrom:
            - configMapRef:
                name: shopora-config        # الإعدادات
          env:
            - name: JWT_SECRET
              valueFrom:
                secretKeyRef:               # السر بيجي من الـ Secret
                  name: shopora-secrets
                  key: JWT_SECRET
          readinessProbe:                   # مايستقبلش طلبات إلا لما /health يرد
            httpGet: { path: /health, port: 8080 }
          resources:
            requests: { cpu: 100m, memory: 128Mi }   # الحد الأدنى المحجوز
            limits:   { cpu: 500m, memory: 384Mi }   # الحد الأقصى
```

### نقاط مهمة

- **الـ requests ضرورية للـ HPA:** الـ HPA بيحسب النسبة من الـ CPU request. من غيرها مش هيشتغل.
- **maxUnavailable: 0** معناها إن الموقع مش بيقع وقت الـ update.
- **ليه الـ Secret مش جوه الملفات؟** الـ workflow بيعمله وقت الـ deploy من GitHub secret، ومش في Git.
- **الـ database الحقيقية للطلبات:** RDS، وعنوانها في الـ Secret (DATABASE_URL).
- **الـ frontend:** Service من نوع NodePort على 30080، وده اللي الـ ALB بيبعت له.

### أوامر kubectl اليومية

```bash
kubectl get pods -n shopora
kubectl get deploy,svc,hpa -n shopora
kubectl logs -n shopora deploy/gateway -f
kubectl describe pod <اسم-الـ-pod> -n shopora      # لو pod مش شغال، شوف Events في الآخر
kubectl exec -it -n shopora deploy/gateway -- sh
kubectl top pods -n shopora                        # استهلاك CPU و RAM
kubectl rollout history deployment/gateway -n shopora
```

---

## 9. الـ Auto-scaling (عرض عملي)

الـ HPA موجود على 4 services: gateway (1 إلى 4 pods) و frontend و productcatalogservice و ordersservice (1 إلى 3). بيزوّد pods لما متوسط الـ CPU يعدي 60% من الـ request.

قبل التجربة ضيف منتجات من الـ Dashboard (الـ loadgenerator محتاج منتجات).

افتح 3 terminals (و export KUBECONFIG في كل واحد):

```bash
# Terminal 1
kubectl get hpa -n shopora -w

# Terminal 2
kubectl get pods -n shopora -w

# Terminal 3: الحمل (Locust)
pip install locust
locust -f src/loadgenerator/locustfile.py --host <website_url> --headless -u 300 -r 20 -t 5m
```

اللي هتشوفه:

1. الـ CPU في الـ HPA يطلع فوق 60%.
2. بعد شوية عدد الـ pods للـ gateway يزيد (1 ثم 2 ثم 3 ...).
3. بعد ما الحمل يقف، بعد حوالي دقيقة يقلّ العدد تاني.

الصور دي (الـ terminals و Grafana panel "Pods per service") هي دليلك في المناقشة.

---

## 10. الـ Monitoring (Prometheus و Grafana)

### إزاي بيشتغل

1. كل service Node.js عندها عنوان /metrics (أرقام زي عدد الطلبات وزمن الرد).
2. الـ ServiceMonitor (monitoring/servicemonitor.yaml) بيقول لـ Prometheus: "اسحب من كل Service عليها label اسمه metrics=true كل 15 ثانية".
3. Prometheus بيخزّن الأرقام. Grafana بيرسمها.

الـ services اللي عليها metrics: gateway و authservice و productcatalogservice و searchservice و ordersservice و paymentservice.

### افتح Grafana

افتح grafana_url، المستخدم admin، والباسورد اللي حطيته في GRAFANA_ADMIN_PASSWORD. من Dashboards افتح "Shopora overview".

### اللوحات في الـ dashboard

| اللوحة | بتقولك إيه |
|---|---|
| Services up | كام service شغالة |
| Requests per second | الحمل الحالي |
| Failed requests (5xx) | نسبة الأخطاء |
| Orders in the last hour | عدد الطلبات (رقم من الـ business) |
| Requests per second by service | مين الأكتر استخدامًا |
| Response time (95th percentile) | سرعة الرد |
| Pods per service و HPA | الـ auto-scaling لحظة بلحظة |
| CPU و Memory per pod | استهلاك الموارد |
| Orders and payments | الطلبات والمدفوعات |
| Products in the search index | حالة الـ search |
| Pod restarts | استقرار النظام |

### الـ Alerts (5 قواعد)

ServiceDown و HighErrorRate و SlowResponses و PodRestartingOften و AutoscalerAtMaximum. بتظهر في Prometheus:

```bash
kubectl port-forward -n monitoring svc/monitoring-kube-prometheus-prometheus 9090
```

افتح http://localhost:9090/targets (لازم الـ 6 services تبقى UP) و http://localhost:9090/alerts.

### لو عايز تجرّب alert

وقّف service: kubectl scale deployment/searchservice -n shopora --replicas=0
وبعد دقيقة هتلاقي ServiceDown. وبعدها رجّعها: --replicas=1

---

## 11. الـ Rollback (3 طبقات)

| الطبقة | إزاي بتحمي |
|---|---|
| 1. RollingUpdate + readinessProbe | الـ pod الجديد الغلط مش بياخد طلبات، والقديم بيفضل شغال (maxUnavailable: 0) |
| 2. الـ workflow | لو الـ deploy فشل أو الـ smoke test فشل، خطوة Rollback بتشتغل تلقائي |
| 3. يدوي | ترجع لأي نسخة قديمة من GitHub أو kubectl |

### شرح scripts/rollback.sh

بيفحص كل Deployment: لو آخر نسخة مش ready بعد 5 ثواني، بيعمل kubectl rollout undo (رجوع للنسخة اللي قبلها). الـ services السليمة مبيلمسهاش.

### تجربة 1: rollback تلقائي (للعرض)

**لازم يكون عملت deploy ناجح مرتين على الأقل**، عشان يبقى فيه نسخة قبلها يرجع لها.

1. تبويب Actions ثم "CI/CD ..." ثم Run workflow.
2. deploy_tag اكتب: this-version-does-not-exist
3. شغّل وافتح الـ job بتاع Deploy to Kubernetes.

اللي هيحصل:

- الـ test والـ build بيتخطوا (ده تشغيل يدوي لنسخة قديمة).
- الـ deploy بيطبّق نسخة مش موجودة، فالـ pods الجديدة تفضل ImagePullBackOff.
- الموقع **بيفضل شغال** كل الوقت (القديم ما اتوقفش).
- بعد حوالي 4 دقايق الـ deploy بيفشل، وخطوة Rollback بتشتغل.
- في الآخر الـ pods كلها رجعت للنسخة القديمة (الـ job يفضل أحمر لأن الـ deploy فشل، بس الموقع سليم).

### تجربة 2: ارجع لنسخة معينة

افتح تاريخ الـ commits في GitHub، وانسخ **رقم الـ commit الكامل** (40 حرف) لنسخة كانت شغالة، واكتبه في deploy_tag وشغّل.

### تجربة 3: من kubectl مباشرة

```bash
kubectl rollout undo deployment/gateway -n shopora
kubectl rollout status deployment/gateway -n shopora
```

---

## 12. التنضيف (مهم للفلوس)

```bash
cd terraform
terraform destroy       # اكتب yes، بيمسح كل حاجة (السيرفر و RDS و S3 و ALB)
```

- بعد الـ destroy، امسح الـ runner القديم: Settings ثم Actions ثم Runners ثم Remove.
- لو هترجع تعرض تاني: terraform apply ثم ansible-playbook (مع token جديد للـ runner) ثم push. **جرّب ده مرة قبل التسليم** عشان تعرف إنه شغال من الصفر.
- لو IP بتاعك اتغير (إنترنت البيت)، غيّره في terraform.tfvars وشغّل terraform apply تاني، وإلا مش هتعرف تدخل SSH و Grafana و kubectl.

---

## 13. الخطة (7 أيام)

| اليوم | الشغل | تعتبره خلص لما |
|---|---|---|
| 1 | Docker محليًا + إصلاح أي build يقع + رفع الكود على GitHub + أول تشغيل للـ workflow (test و build و push) | الـ images ظاهرة في Packages، والـ test والـ build أخضر |
| 2 | Terraform apply + Ansible (مع الـ runner) | kubectl get nodes يرد، والـ runner Idle في GitHub |
| 3 | الأسرار في GitHub + أول deploy | الموقع يفتح على عنوان الـ ALB |
| 4 | الـ monitoring + تجربة الـ auto-scaling | Grafana بيعرض الأرقام والـ pods بتزيد تحت الحمل |
| 5 | تجربة الـ rollback + destroy ثم إعادة بناء كاملة | تعرف تبني كل حاجة من الصفر |
| 6 | توثيق: screenshots و ملف شرح ومقدمة العرض + فيديو احتياطي للعرض | كل بند من الـ 9 ليه دليل |
| 7 | بروفة كاملة للمناقشة + وقت احتياطي لأي مشكلة | |

### نصايح

- **الفيديو الاحتياطي:** سجّل شاشتك وانت بتعمل الـ push والـ pipeline والـ auto-scaling والـ rollback. لو AWS وقف يوم التسليم عندك دليل.
- **لو AWS ضيّع وقت كتير:** شغّل نفس k8s/ على minikube أو kind على جهازك (استخدم k8s/optional/postgres-local.yaml بدل RDS، وغيّر STORAGE_DRIVER لـ local في 01-config.yaml). مش هتبقى زي الأصل لكن هتعرض Kubernetes و HPA و Prometheus.
- **مشي الأول بأبسط نسخة** لكل بند، وبعدها حسّن.

---

## 14. أسئلة المناقشة المتوقعة

| السؤال | الإجابة المختصرة |
|---|---|
| إيه الفرق بين CI و CD؟ | CI: كل commit يتعمله test و build أوتوماتيك. CD: النسخة اللي عدّت بتتنشر على السيرفر أوتوماتيك |
| ليه GitHub Actions؟ | الكود على GitHub فمفيش سيرفر CI نصبّه ونصونه. وبيشتغل بملف YAML في نفس الـ repo |
| ليه self-hosted runner؟ | عشان الـ deploy يوصل للـ cluster من جوه من غير ما نفتح بورتات للإنترنت. الـ runner بيتصل بـ GitHub مش العكس |
| إيه الفرق بين Terraform و Ansible؟ | Terraform بيبني البنية (سيرفرات وشبكة وقواعد بيانات). Ansible بيجهّز اللي جواها (يثبّت برامج ويظبط إعدادات) |
| ليه Kubernetes؟ | تشغيل وتوسيع وتحديث الـ containers لوحده، وبيرجّع الـ pod لو وقع |
| الـ HPA بيشتغل إزاي؟ | بيقيس متوسط الـ CPU للـ pods، ولو فوق 60% من الـ request بيزوّد الـ pods (لحد الحد الأقصى) |
| إزاي الـ rollback بيشتغل؟ | RollingUpdate بيحتفظ بالنسخ القديمة. لو الجديدة مبقتش ready، الـ workflow بينفّذ rollout undo |
| إزاي مفيش downtime وقت الـ update؟ | maxUnavailable: 0، والـ pod الجديد لازم يعدي الـ readinessProbe قبل ما القديم يتوقف |
| ليه الـ tag رقم الـ commit؟ | النسخة ثابتة ومعروفة، فنقدر نرجع لأي نسخة بالظبط. latest بتتغير فمينفعش لـ rollback |
| ليه Prometheus بيسحب (pull)؟ | هو اللي بيروح لكل service ويقرأ /metrics. لو service وقعت، يعرف فورًا (up = 0) |
| ليه الـ database في RDS مش في الـ cluster؟ | الـ database لازم تتحمل أكتر من الـ pods: backups وصيانة من AWS. الـ cluster ممكن يتمسح ويتبني تاني |
| إزاي الأسرار محمية؟ | مش في Git. في GitHub secrets، وبتتحول لـ Kubernetes Secret وقت الـ deploy |
| ليه الصور في S3؟ | لو الـ pod اتمسح أو اتكررت نسخ، الصور مبتضيعش، وكل النسخ بتشوف نفس الصور |
| ليه الـ ALB مش الـ NodePort مباشرة؟ | الـ ALB بيعمل health checks وبيوزع الحمل، ويكبر مع الوقت (أكتر من سيرفر) |

---

## 15. مشاكل ممكن تقابلك

| المشكلة | الحل |
|---|---|
| Actions: الـ push لـ GHCR رجّع `permission_denied: write_package` | تأكد من Workflow permissions: Read and write، ومن إن build job عنده `packages: write`. بعد كده من إعدادات الـ package في GitHub Packages، Manage Actions access، اسمح للـ repository بالوصول أو اربط الـ package بالـ repository |
| Actions: الـ test بتاع service فشل | افتح الـ log بتاعه. غالبًا الـ database لسه مبدأتش (الـ health check بيستناها) أو اختبار فشل فعلًا |
| Actions: الـ deploy job واقف على Waiting for a runner | الـ runner مش شغال. شوف Settings ثم Actions ثم Runners (لازم Idle). على السيرفر: sudo systemctl status actions.runner.* |
| Actions: secrets.SHOPORA_SECRETS_ENV فاضي | الـ secret اسمه غلط، أو اتعمل في Environment مش Repository |
| Terraform: خطأ في provider أو argument | ابعتلي الخطأ كامل (ماجربتش plan) |
| Terraform: BucketAlreadyExists | شغّل apply تاني (الاسم فيه كلمات عشوائية) |
| Ansible: SSH timeout | استنى دقيقة بعد apply، وتأكد إن my_ip_cidr هو IP بتاعك الحالي |
| Ansible: الـ runner مسجّل بخطأ token | الـ token صالح ساعة بس. اعمل واحد جديد وشغّل: ansible-playbook site.yml --tags runner -e ... |
| Pods: ImagePullBackOff | الـ login (GHCR_PULL_USER و GHCR_PULL_TOKEN) غلط، أو النسخة مش موجودة في Packages. kubectl describe pod يوضح السبب |
| Pods: CrashLoopBackOff | kubectl logs وشوف السبب (غالبًا سر ناقص في الـ Secret أو الـ database لسه بتقوم) |
| ordersservice مش بيتصل بالـ DB | تأكد إن DATABASE_URL صح وإن الـ security group بتاعت RDS بتسمح (Terraform بيعملها) |
| الموقع بيفتح بس الصور لا | تأكد من S3_BUCKET و S3_REGION في الأسرار، وإن policy الـ bucket اتطبقت |
| الـ ALB بيرجّع 502 أو 503 | الـ frontend مش ready. kubectl get pods -n shopora. وشوف الـ target health في AWS (EC2 ثم Target Groups) |
| Grafana مفيهاش بيانات | افتح Prometheus targets (الخطوة 10) وتأكد إن الـ services UP |
| terraform destroy علّق | غالبًا ENI أو RDS لسه بتتمسح. استنى وشغّله تاني |

---

## 16. ملاحظات أمان (للمناقشة، بصراحة)

الإعداد ده مناسب لمشروع تخرج، ومش production. اللي ناقص وتقدر تقوله:

- الموقع على HTTP. للـ HTTPS محتاج domain وشهادة (AWS Certificate Manager) على الـ ALB.
- سيرفر Kubernetes واحد، فلو وقع الموقع بيقع. في production: أكتر من node وأكتر من availability zone.
- Mongo و Redis جوه الـ cluster من غير باسورد (شبكة داخلية). في production: باسورد أو خدمة مُدارة.
- الـ Secrets في Kubernetes مش مشفّرة افتراضيًا (base64 بس).
- نستخدم الـ default VPC. في production: VPC خاص و private subnets.
- فتحنا SSH و kubectl و Grafana على IP بتاعك بس.
- القراءة العامة على S3 محدودة على فولدرين للصور.
- الـ token بتاع قراءة الـ images (read:packages) بيتخزن كـ secret، وصلاحيته قراءة بس.
- الـ self-hosted runner ينفّذ كود الـ workflow على السيرفر، فاستخدم repo private، ولا تشغّله على PRs من حد غريب.
