# Create the venv, install dependencies and run the backend on 127.0.0.1:8317.
$ErrorActionPreference = "Stop"
Set-Location -Path $PSScriptRoot

$py = Join-Path $PSScriptRoot ".venv\Scripts\python.exe"
if (-not (Test-Path $py)) {
    python -m venv .venv
    if ($LASTEXITCODE -ne 0) { throw "could not create the virtual environment" }
}

& $py -m pip install --quiet --disable-pip-version-check -r requirements.txt
if ($LASTEXITCODE -ne 0) { throw "pip install failed" }

& $py -m uvicorn app.main:app --host 127.0.0.1 --port 8317 --workers 1 @args
exit $LASTEXITCODE
