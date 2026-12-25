from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock

import pytest

from app.knowledge.service import KnowledgeQuery, KnowledgeService

pytestmark = pytest.mark.unit


def _result(rows):
    result = Mock()
    result.fetchall.return_value = rows
    result.fetchone.return_value = rows[0] if rows else None
    return result


@pytest.mark.asyncio
async def test_search_uses_embedding_and_applies_filters():
    first = SimpleNamespace(
        id=1,
        title="Long article",
        slug="long-article",
        content="x" * 501,
        tags=["billing"],
        difficulty="beginner",
        distance=0.25,
    )
    second = SimpleNamespace(
        id=2,
        title="Short article",
        slug="short-article",
        content="short",
        tags=[],
        difficulty="beginner",
        distance=0.5,
    )
    db = Mock()
    db.execute = AsyncMock(return_value=_result([first, second]))
    embedder = Mock()
    embedder.embed = AsyncMock(return_value=[0.1, 0.2])
    service = KnowledgeService(db)

    rows = await service.search(
        KnowledgeQuery(
            query="invoice totals",
            category_id=2,
            difficulty="beginner",
            limit=3,
        ),
        embedding_model=embedder,
    )

    assert rows[0] == {
        "id": 1,
        "title": "Long article",
        "slug": "long-article",
        "content": "x" * 500 + "...",
        "tags": ["billing"],
        "difficulty": "beginner",
        "relevance_score": 0.75,
    }
    assert rows[1] == {
        "id": 2,
        "title": "Short article",
        "slug": "short-article",
        "content": "short",
        "tags": [],
        "difficulty": "beginner",
        "relevance_score": 0.5,
    }
    embedder.embed.assert_awaited_once_with("invoice totals")
    sql, params = db.execute.await_args.args
    assert "embedding <->" in sql
    assert "category_id = :category_id" in sql
    assert "difficulty = :difficulty" in sql
    assert params == {
        "query_embedding": str([0.1, 0.2]),
        "limit": 3,
        "category_id": 2,
        "difficulty": "beginner",
    }


@pytest.mark.asyncio
async def test_search_falls_back_to_text_and_filters_by_category():
    first = SimpleNamespace(
        id=3,
        title="Tax guide",
        slug="tax-guide",
        content="y" * 501,
        tags=["tax"],
        difficulty="advanced",
    )
    second = SimpleNamespace(
        id=4,
        title="Payroll",
        slug="payroll",
        content="short",
        tags=None,
        difficulty="beginner",
    )
    db = Mock()
    db.execute = AsyncMock(return_value=_result([first, second]))
    service = KnowledgeService(db)

    rows = await service.search(KnowledgeQuery(query="tax", category_id=7, limit=2))

    assert [(row["id"], row["content"]) for row in rows] == [
        (3, "y" * 500 + "..."),
        (4, "short"),
    ]
    assert "relevance_score" not in rows[0]
    sql, params = db.execute.await_args.args
    assert "ILIKE :query" in sql
    assert "category_id = :category_id" in sql
    assert params == {"query": "%tax%", "limit": 2, "category_id": 7}


@pytest.mark.asyncio
async def test_get_article_returns_mapping_or_none():
    db = Mock()
    service = KnowledgeService(db)
    db.execute = AsyncMock(return_value=_result([{"id": 1, "slug": "guide"}]))
    assert await service.get_article("guide") == {"id": 1, "slug": "guide"}

    db.execute = AsyncMock(return_value=_result([]))
    assert await service.get_article("missing") is None


@pytest.mark.asyncio
async def test_get_by_category_returns_mappings():
    rows = [
        {"id": 1, "title": "A", "slug": "a"},
        {"id": 2, "title": "B", "slug": "b"},
    ]
    db = Mock()
    db.execute = AsyncMock(return_value=_result(rows))
    service = KnowledgeService(db)

    result = await service.get_by_category(4)

    assert result == rows
    db.execute.assert_awaited_once()
    _sql, params = db.execute.await_args.args
    assert params == {"category_id": 4}


@pytest.mark.asyncio
@pytest.mark.parametrize(
    "start_difficulty,expected",
    [
        ("intermediate", ["intermediate", "advanced"]),
        ("unknown", ["beginner", "intermediate", "advanced"]),
    ],
)
async def test_get_learning_path_slices_from_requested_difficulty(
    start_difficulty: str,
    expected: list[str],
):
    db = Mock()
    db.execute = AsyncMock(return_value=_result([{"id": 1, "slug": "a"}]))
    service = KnowledgeService(db)

    rows = await service.get_learning_path(start_difficulty)

    assert rows == [{"id": 1, "slug": "a"}]
    _sql, params = db.execute.await_args.args
    assert params == {"difficulties": expected}


@pytest.mark.asyncio
async def test_search_text_fallback_applies_difficulty_and_deterministic_order():
    first = SimpleNamespace(
        id=5,
        title="Advanced tax guide",
        slug="advanced-tax-guide",
        content="advanced content",
        tags=["tax"],
        difficulty="advanced",
    )
    db = Mock()
    db.execute = AsyncMock(return_value=_result([first]))
    service = KnowledgeService(db)

    rows = await service.search(
        KnowledgeQuery(query="tax", difficulty="advanced", limit=2)
    )

    assert [row["id"] for row in rows] == [5]
    assert rows[0]["difficulty"] == "advanced"
    sql, params = db.execute.await_args.args
    assert "difficulty = :difficulty" in sql
    assert "ORDER BY title, id LIMIT :limit" in sql
    assert params == {
        "query": "%tax%",
        "limit": 2,
        "difficulty": "advanced",
    }


@pytest.mark.parametrize("limit", [0, 51])
def test_knowledge_query_rejects_out_of_range_limit(limit: int):
    with pytest.raises(ValueError):
        KnowledgeQuery(query="tax", limit=limit)
