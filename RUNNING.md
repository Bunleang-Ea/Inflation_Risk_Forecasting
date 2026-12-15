# RUNNING.md — how to run this project

Everything below was executed and verified on this machine (CachyOS / Python 3.14.10).

---

## 1. Services currently running

| Service | URL | Notes |
|---|---|---|
| **Streamlit app (FastAPI version)** | <http://localhost:8501> | the one to click around in |
| FastAPI backend | <http://localhost:8000> | interactive docs: <http://localhost:8000/docs> |
| **Streamlit app (Django version)** | <http://localhost:8502> | same UI, talking to Django instead |
| Django backend | <http://localhost:8001> | admin: <http://localhost:8001/admin> |

Ports 8000/8001 bind to 127.0.0.1 only; 8501/8502 are reachable from your
phone on the same network (`http://<your-lan-ip>:8501`).

## 2. Start / stop / restart

```bash
cd ~/Documents/Projects/Inflation_Risk_Forecasting

./start.sh          # FastAPI :8000 + Streamlit :8501   (the README's Option A)
./start.sh django   # Django  :8001 + Streamlit :8502   (Option B)
./start.sh all      # both pairs  <-- what is running now

./stop.sh           # stop Option A
./stop.sh django    # stop Option B
./stop.sh all       # stop everything
```

`start.sh` is idempotent — a service whose port is already open is skipped, so you
can re-run it any time. Logs: `.run/<name>.log`, pids: `.run/<name>.pid`.

These are plain background processes (`setsid nohup`). They survive closing the
terminal, but **not a reboot** — after logging back in, run `./start.sh all` again.

## 3. Fresh setup from zero (e.g. on another machine)

```bash
git clone https://github.com/Bunleang-Ea/Inflation_Risk_Forecasting.git
cd Inflation_Risk_Forecasting
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt \
                       -r backend_fastapi/requirements.txt \
                       -r backend_django/requirements.txt \
                       -r frontend/requirements.txt
python3 -V     # 3.14.10 here; all packages installed from cp314 wheels (no compiling)
```

## 4. ML pipeline

```bash
.venv/bin/python -m ml.data.make_dataset   # raw -> data/processed/clean.csv (252 x 8)
.venv/bin/python -m ml.train               # compare 4 models, tune, evaluate, save
.venv/bin/python -m pytest -q              # 8 passed
```

Expected output of `ml.train` (reproduces exactly every run, `random_state=42`):

```
1) Comparing models (5-fold CV on training set):
  Linear Regression      neg_root_mean_squared_error = -0.6897 ± 0.0824
  Ridge                  neg_root_mean_squared_error = -0.6984 ± 0.1064
  Random Forest          neg_root_mean_squared_error = -1.1262 ± 0.3047
  Gradient Boosting      neg_root_mean_squared_error = -0.9730 ± 0.1495
2) Tuning best model: Linear Regression
3) Evaluating on the TEST set:
   mae 0.4375   rmse 0.6489   r2 0.9804
```

## 5. Notebooks

```bash
.venv/bin/jupyter lab                      # 01 → 02 → 03 → 04
```

All four execute top-to-bottom with no errors and render their charts inline.
To re-run them headlessly without touching the originals:

```bash
.venv/bin/jupyter nbconvert --to notebook --execute notebooks/04_evaluation.ipynb \
  --output-dir /tmp/nbrun
```

## 6. API endpoints (identical on both backends)

| Method | URL | Purpose |
|---|---|---|
| GET | `/api/health` | liveness |
| GET | `/api/schema` | model input fields (builds the form) |
| GET | `/api/data?limit=100` | clean data rows (`limit` up to 10000) |
| GET | `/api/metrics` | best model, CV table, test metrics, feature importance |
| POST | `/api/train` | re-run the pipeline (~3.6 s) |
| POST | `/api/predict` | `{"features": {...}}` → prediction |
| GET | `/api/predictions` | recent predictions |

Quick check:

```bash
curl -s localhost:8000/api/health
curl -s -X POST localhost:8000/api/predict -H 'Content-Type: application/json' \
  -d '{"features":{"CPI_all_item":211.53,"MoM_Change_CPI_all_item":0.58,
       "CPI_3_Month_Moving_Avg":211.05,"CPI_12_Month_Moving_Avg":208.99,
       "YoY_3_Month_Avg":1.39,"YoY_12_Month_Avg":2.52}}'
# -> {"prediction":1.4493}
```

---

## 7. What was changed to make it run (and why)

The repo was copied from a *customer-churn* template; several notebook cells still
referenced churn-only columns and classification-only plots, so 3 of the 4 notebooks
crashed. Changes, all verified by re-running:

**`notebooks/01_eda.ipynb`** — cells 8-18 rewritten for the CPI dataset
(old cells did `df["province"]`, `df["age"]`, `df["total_charges_usd"]`,
churn-rate-by-contract-type charts → `KeyError: 'province'`).
Now: date-axis integrity, CPI/target sanity checks, target distribution,
scatter plots and a correlation matrix of the real features.

**`notebooks/02_data_cleaning.ipynb`** — cells 5, 6, 8, 15
(province/payment_method/churn spelling maps and `total_charges_usd`/`signup_date`
casts → `KeyError`). Now standardises the `Date` column and guards `CPI_all_item > 0`.
The cleaning log table now lists this dataset's decisions.

**`notebooks/03_modeling.ipynb`** — cell 2 only: the "target balance" line printed a
201-entry dict for a continuous target; it now prints a summary dict when
`TASK_TYPE == "regression"` and keeps the old behaviour for classification.

**`notebooks/04_evaluation.ipynb`** — cells 1, 5-8, 10, 11, 14
(`ConfusionMatrixDisplay`/`RocCurveDisplay`/`precision_recall_curve` on a regressor →
`ValueError: ConfusionMatrixDisplay.from_estimator only supports classifiers`).
Now: predicted-vs-actual + residual plots, residual-over-time (mapped back via
`X_test.index`), worst-10-errors table, error by CPI quartile, and a conclusion prompt
written for inflation.

**`ml/evaluate.py`** (lines 4-10) — `matplotlib.use("Agg")` ran unconditionally on
import, so notebooks 03/04 that import `ml.train` silently lost every inline chart
(`FigureCanvasAgg is non-interactive`). It is now applied only outside Jupyter
(`"ipykernel" not in sys.modules`). API/server behaviour is unchanged.

**`frontend/views/home.py`** (line 117 block) — `SyntaxWarning: "\l" is an invalid
escape sequence` from `$\le 3.0\%$`. Backslashes doubled (`\\le`, `\\%`); the runtime
string is byte-identical (verified: all 70 string literals unchanged), so the LaTeX
renders the same but the warning is gone.

**Added:** `start.sh`, `stop.sh`, this file, and `.run/` in `.gitignore`.

Regenerated (not hand-edited): `models/*`, `reports/figures/*`, `data/processed/clean.csv`
— these are build artifacts and now match the current code exactly.

## 8. Things worth knowing

- **Versions are newer than declared.** The repo asks for `django>=5.1`, `streamlit>=1.50`,
  `pandas>=2.0`; this venv resolved to Django **6.1.3**, Streamlit **1.67.0**,
  pandas **3.1.1**, numpy **2.5.5**, scikit-learn **1.9.1** — all still compatible.
- **The model is extremely accurate (R² 0.98) for a suspicious reason:** the target
  (YoY inflation) is highly autocorrelated and `YoY_3_Month_Avg` correlates at r ≈ 0.97,
  so the model largely reproduces recent momentum. Worth saying out loud in the report
  before a lecturer says it for you.
- **The frontend has an offline fallback** (`api_client.py`): if the backend is down,
  it loads `ml.service` in-process instead of failing. So "the app works" alone does
  *not* prove the API works — check the sidebar badge still says
  `Backend connected (fastapi|django)`.
- **Django needs migrations once** per checkout: `manage.py migrate` (already done,
  `db.sqlite3` is gitignored).

## 9. Troubleshooting

| Symptom | Fix |
|---|---|
| `Cannot connect to the backend` in the app | `./start.sh` — then reload the page |
| Port already in use | `./stop.sh all` then `./start.sh all` |
| `ModuleNotFoundError: ml` | run from the **project root**, or use `.venv/bin/python` |
| Notebook charts missing | check you are on the patched `ml/evaluate.py` |
| After reboot nothing runs | background processes do not survive reboots: `./start.sh all` |
