# Temporary: nixpkgs 08188e7 ships SQLAlchemy 2.1 without the OpenTelemetry SQLAlchemy
# compatibility patch (https://github.com/NixOS/nixpkgs/commit/b87c95eec4), and FastAPI
# 0.162 emits native spans that break seven opentelemetry-instrumentation-fastapi tests.
# Remove this overlay and its import once the locked nixpkgs includes both fixes.
_final: prev:
let
  patchSqlalchemy =
    pkg:
    pkg.overridePythonAttrs (old: {
      postPatch = (old.postPatch or "") + ''
        sed -i -E 's/sqlalchemy >= 1\.0\.0, < [0-9.]+/sqlalchemy >= 1.0.0/' src/opentelemetry/instrumentation/sqlalchemy/package.py
      '';
      pythonRelaxDeps = (old.pythonRelaxDeps or [ ]) ++ [ "sqlalchemy" ];
      passthru = (old.passthru or { }) // {
        autoUpdate = false;
      };
    });
  patchFastapi =
    pkg:
    pkg.overridePythonAttrs (old: {
      disabledTestPaths = (old.disabledTestPaths or [ ]) ++ [
        "instrumentation/opentelemetry-instrumentation-fastapi/tests/test_fastapi_instrumentation.py::TestFastAPIManualInstrumentation::test_sub_app_fastapi_call"
        "instrumentation/opentelemetry-instrumentation-fastapi/tests/test_fastapi_instrumentation.py::TestFastAPIManualInstrumentation::test_uninstrument_app"
        "instrumentation/opentelemetry-instrumentation-fastapi/tests/test_fastapi_instrumentation.py::TestFastAPIManualInstrumentation::test_uninstrument_app_after_instrument"
        "instrumentation/opentelemetry-instrumentation-fastapi/tests/test_fastapi_instrumentation.py::TestFastAPIFallback::test_no_instrumentation"
        "instrumentation/opentelemetry-instrumentation-fastapi/tests/test_fastapi_instrumentation.py::TestFastAPIHostHeaderURL::test_sub_app_fastapi_call"
        "instrumentation/opentelemetry-instrumentation-fastapi/tests/test_fastapi_instrumentation.py::TestFastAPIHostHeaderURLNewSemconv::test_sub_app_fastapi_call"
        "instrumentation/opentelemetry-instrumentation-fastapi/tests/test_fastapi_instrumentation.py::TestFastAPIHostHeaderURLBothSemconv::test_sub_app_fastapi_call"
      ];
      passthru = (old.passthru or { }) // {
        autoUpdate = false;
      };
    });
in
{
  python3Packages = prev.python3Packages.overrideScope (
    _final: super: {
      opentelemetry-instrumentation-sqlalchemy = patchSqlalchemy super.opentelemetry-instrumentation-sqlalchemy;
      opentelemetry-instrumentation-fastapi = patchFastapi super.opentelemetry-instrumentation-fastapi;
    }
  );
}
