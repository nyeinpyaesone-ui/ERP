.PHONY: help install dev build test clean docker-up docker-down push status lint guard jev-detect jev-intercept-start jev-intercept-judge jev-validate

help:
	@echo "ERP SOLUTION — Available Commands"
	@echo ""
	@echo "  make install      Install all dependencies"
	@echo "  make dev          Start development environment"
	@echo "  make build        Build production images"
	@echo "  make test         Run all tests"
	@echo "  make clean        Clean build artifacts"
	@echo "  make docker-up    Start Docker services"
	@echo "  make docker-down  Stop Docker services"
	@echo "  make lint         Run linters"
	@echo "  make push         Push current feature branch (no automatic commit)"
	@echo "  make status       Show repository status"

# Portable npm: prefer npm on PATH (10.9.2 here), fall back to the volatile npm10 bootstrap
NPM ?= $(shell command -v npm >/dev/null 2>&1 && echo npm || echo node /tmp/opencode/npm10/package/bin/npm-cli.js)

install:
	cd backend && python3 -m venv venv && . venv/bin/activate && pip install -r requirements-dev.txt
	cd backend/frontend-react && $(NPM) install
	cd mobile && npm install

dev:
	docker compose up -d postgres redis
	@echo "Start backend:  cd backend && . venv/bin/activate && uvicorn app.main:app --reload"
	@echo "Start frontend: cd backend/frontend-react && $(NPM) run dev"
	@echo "Start mobile:   cd mobile && npx expo start"

build:
	docker compose build

test:
	cd backend && . venv/bin/activate && pytest
	cd backend/frontend-react && $(NPM) test

lint:
	cd backend && . venv/bin/activate && ruff check . && black --check .
	cd backend && . venv/bin/activate && mypy app/ --ignore-missing-imports || true
	cd backend/frontend-react && $(NPM) run lint

guard:
	./scripts/repo-guard.sh

clean:
	find . -type d -name node_modules -exec rm -rf {} + 2>/dev/null || true
	find . -type d -name __pycache__ -exec rm -rf {} + 2>/dev/null || true
	find . -type f -name "*.pyc" -delete 2>/dev/null || true

docker-up:
	docker compose up -d

docker-down:
	docker compose down

push:
	@branch="$$(git branch --show-current)"; \
	if [ -z "$branch" ]; then \
		echo "ERROR: detached HEAD; switch to a feature branch first."; exit 1; \
	fi; \
	if [ "$branch" = "main" ]; then \
		echo "ERROR: direct pushes to main are blocked. Push a feature branch and open a pull request."; exit 1; \
	fi; \
	git push --set-upstream origin "$branch"

status:
	git status -sb
	@echo "Commits: $$(git rev-list --count HEAD)"
	@echo "Files:   $$(git ls-files | wc -l)"

# Jev skills integration
jev-detect:
	@python3 .opencode/skills/jev-dynamic-detect/scripts/detect_optimized.py "$(task)"

jev-intercept-start:
	@cd backend && . venv/bin/activate && JEV_INTERCEPT=1 uvicorn app.main:app --reload

jev-intercept-judge:
	@cd backend && . venv/bin/activate && python ../.opencode/skills/jev-intercept/scripts/jev_judge.py

jev-validate:
	@python3 /home/admin/.opencode/skills/jev/scripts/jev.py decide /home/admin/.opencode/skills/jev-devops/assets/1-triage.json --dry-run
	@python3 /home/admin/.opencode/skills/jev/scripts/jev.py decide /home/admin/.opencode/skills/jev-devops/assets/2-code-review.json --dry-run
	@python3 /home/admin/.opencode/skills/jev/scripts/jev.py decide /home/admin/.opencode/skills/jev-devops/assets/3-route.json --dry-run
	@python3 /home/admin/.opencode/skills/jev/scripts/jev.py decide /home/admin/.opencode/skills/jev-devops/assets/4-documents.json --dry-run
	@python3 /home/admin/.opencode/skills/jev/scripts/jev.py decide /home/admin/.opencode/skills/jev-devops/assets/5-context.json --dry-run