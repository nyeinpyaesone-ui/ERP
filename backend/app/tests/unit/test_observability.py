from fastapi.testclient import TestClient

from app.main import create_app


def test_request_id_is_returned_and_metrics_are_exposed():
    app = create_app({"ENVIRONMENT": "test"}, mounts=[])
    client = TestClient(app)

    response = client.get("/", headers={"X-Request-ID": "test-correlation-123"})

    assert response.status_code == 200
    assert response.headers["X-Request-ID"] == "test-correlation-123"

    metrics = client.get("/metrics")
    assert metrics.status_code == 200
    assert "erp_http_requests_total" in metrics.text
    assert "erp_http_request_duration_seconds" in metrics.text


def test_invalid_request_id_is_replaced():
    app = create_app({"ENVIRONMENT": "test"}, mounts=[])
    response = TestClient(app).get("/", headers={"X-Request-ID": "bad\nrequest-id"})

    assert response.status_code == 200
    assert response.headers["X-Request-ID"] != "bad\nrequest-id"
    assert len(response.headers["X-Request-ID"]) == 36
