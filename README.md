# Multi-Agent Development Platform

## Core Features

- Connect to and synchronize GitHub repositories, including Issues, Pull Requests, PR files, review comments, workflow runs, jobs, and logs.
- **Issue Analysis:** Issue classification, priority assessment, complexity estimation, assignee recommendations, duplicate detection, and actionable checklists.
- **PR Review:** Change summaries, key modifications, risk identification, review checklists, testing recommendations, and files requiring additional attention.
- **CI Debugging:** Failure classification, potential root cause analysis, troubleshooting steps, and relevant contextual information.
- **Agent Chat:** `ChatAgent` leverages native tool calling to integrate workspace tools, memory, RAG, Issue analysis, PR review, CI debugging, weekly reports, and safety tools.
- **Multi-Agent Workflow:** `WorkflowOrchestrator` coordinates a Planner → Specialized Agents → Observer → Synthesis workflow for PR merge readiness assessment, blocker identification, priority evaluation, and cross-domain engineering decisions.
- **Skill Runtime:** Dynamically selects `SKILL.md` based on explicit user selection or predefined triggers, loading complete instructions and restricted resources only for relevant tasks. Explicitly activated skills enforce tool allowlists. Specialized agents within multi-agent workflows load their respective skills, while skill versions, activation reasons, instruction summaries, and execution validation are recorded in execution traces.
- **Workspace Tools:** Securely list files, read file contents, and search local source code.
- **RAG-Based Knowledge Retrieval:** Focuses on Issue descriptions, PR descriptions and review comments, failed CI logs, project documentation, uploaded knowledge, and approved long-term memory. Current source code is accessed through workspace tools and lexical search, while team information and real-time status are retrieved through structured queries.
- **Engineering Reports:** Generate weekly engineering reports.
- **Basic Evaluation:** Covers Issue classification, PR coverage, RAG hit rate, tool schema readiness, and structured output validation.

## Tech Stack

- **Backend:** Python, FastAPI, Pydantic, SQLAlchemy, PostgreSQL, Milvus, httpx, LangChain.
- **Agent Orchestration:** Native tool calling and specialized analysis agents.
- **Frontend:** Next.js, TypeScript, Tailwind CSS, React Query.
- **Infrastructure:** Docker Compose and `.env` configuration.

## Architecture

```mermaid
flowchart TD
    FE["Next.js Frontend"] --> API["FastAPI Backend"]
    API --> DB["PostgreSQL"]
    API --> Milvus["Milvus Vector Database"]
    API --> GH["GitHub REST API"]
    API --> LLM["OpenAI-Compatible LLM API"]
    API --> Conv["Conversational Agent"]
    Conv --> Workflow["Workflow Orchestrator"]
    Workflow --> Planner["Planner Agent"]
    Workflow --> Observer["Observer Agent"]
    Workflow --> Synthesis["Synthesis Agent"]
    Conv --> Workspace["Workspace Tools"]
    Conv --> Memory["Memory / RAG Tools"]
    Conv --> Issue["Issue Analysis Agent"]
    Conv --> PR["PR Review Agent"]
    Conv --> CI["CI Debugging Agent"]
    Conv --> Report["Report Agent"]
    Conv --> Safety["Safety Agent"]
    Conv --> Skills["Skill Registry"]
```

## Quick Start

```bash
cp .env.example .env
docker compose up -d postgres etcd minio milvus

cd backend
python -m venv .venv
.venv\Scripts\activate
pip install -r requirements.txt
uvicorn app.main:app --reload
```

Open another terminal:

```bash
cd frontend
npm install
npm run dev
```

Default service URLs:

- Backend: http://localhost:8000
- API Documentation: http://localhost:8000/docs
- Frontend: http://localhost:3000

## RAG Knowledge Base System

The platform includes a comprehensive Retrieval-Augmented Generation (RAG) system featuring a knowledge base creation wizard, document parsing, paragraph-aware chunking, embedding generation, hybrid vector and keyword retrieval, reranking, retrieval testing, a question-answering studio, context assembly, evidence-grounded answer generation, and numbered citations.

Supported document formats include TXT, Markdown, PDF, DOCX, JSON, CSV, and log files. Duplicate files are detected and skipped using SHA-256 content hashing.

The conversational pipeline adopts a hybrid RAG approach. Before invoking ChatAgent, `ContextAssembler` retrieves relevant evidence based on the original user query and injects it into the context. During the reasoning loop, the model can further invoke `rag.search_similar_documents` as a tool to rewrite queries, perform iterative retrieval across different sources, and cross-check answers against multiple tool results.

The platform does not vectorize all private-domain data. Only reusable, unstructured knowledge that benefits from cross-source semantic retrieval is indexed in the RAG system.

Source code and configuration files are retrieved from the current checkout, primarily through `workspace.search_code` and `workspace.read_file`. Structured or derived information, such as Issue, PR, and CI status fields, team members, and weekly reports, is retrieved directly from databases or APIs.

RAG results serve as candidate evidence. Questions involving real-time status or current source code must still be verified against authoritative data sources.

After upgrading from an older version, call `POST /api/rag/{repo_id}/reindex` once for each knowledge base. Reindexing removes obsolete vectors and legacy conversation documents according to the updated indexing policies. Deploying the updated code alone does not automatically remove existing indexes.

### Local Demo Environment

To validate the user interface, structured data handling, and fallback responses without an LLM, Windows users can start a local SQLite demo environment using:

```powershell
.\scripts\start_rag.ps1
```

This script disables Milvus, uses deterministic embeddings and heuristic reranking, and disables the default `0.8` score threshold for the demo knowledge base to prevent all candidates from being filtered out when only keyword retrieval is available.

The demo environment can be used to validate:

- User interface functionality.
- Document upload and parsing.
- Relational database storage.
- The keyword retrieval branch of hybrid search.
- Evidence and citation presentation.

However, the vector retrieval status is explicitly marked as `degraded`. This environment cannot be used to demonstrate that the complete RAG pipeline is operational.

To validate vector retrieval, hybrid search, and index rebuilding, start PostgreSQL, etcd, MinIO, and Milvus by following the Quick Start instructions.

### Embedding and Reranking Configuration

The default knowledge base configuration uses `Qwen/Qwen3-Embedding-0.6B` for embeddings and `qwen3-rerank` for reranking.

Install the dependencies in `backend/requirements-local-embedding.txt` to enable local Qwen embedding inference.

Alternatively, configure `DASHSCOPE_API_KEY` and `RERANK_BASE_URL` to use Alibaba Cloud Model Studio's `text-embedding-v4` and `qwen3-rerank` services.

If the required embedding dependencies are unavailable, the system explicitly reports an error rather than silently switching to a different vector space in production configurations. Deterministic embeddings are explicitly enabled only in the local demo script.

If `LLM_API_KEY` has already been configured, enable LLM-based answer generation using:

```powershell
.\scripts\start_rag.ps1 -UseConfiguredLLM
```

### RAG API Endpoints

```text
POST /api/rag/knowledge-bases
GET  /api/rag/knowledge-bases
GET  /api/rag/knowledge-bases/{repo_id}
POST /api/rag/knowledge-bases/{repo_id}/documents
POST /api/rag/knowledge-bases/{repo_id}/retrieval-tests
GET  /api/rag/{repo_id}/status
POST /api/rag/{repo_id}/search
POST /api/rag/{repo_id}/ask
POST /api/rag/{repo_id}/reindex
```

## ChatAgent RAGAS Evaluation

After starting the main application, navigate to `http://127.0.0.1:3000/evals`, select a repository, a fixed evaluation suite, and a Top-K value, and click the button to run the fixed RAGAS evaluation.

The evaluation executes the production ChatAgent and its toolset within isolated sessions, collecting evidence from both initial retrieval and subsequent agent-driven retrieval.

The system uses the Ragas 0.4 Collections API to calculate the following metrics:

- **Context Precision:** Measures the relevance and ranking quality of retrieved contexts.
- **Context Recall:** Measures whether retrieved contexts cover the information required by the reference answer.
- **Faithfulness:** Measures whether generated claims are supported by the retrieved evidence.
- **Answer Relevancy:** Measures how relevant the generated answer is to the user's question.
- **Agent Goal Accuracy:** Measures whether the agent successfully achieves the intended task objective.

Evaluation results include the evaluation suite hash, scoring thresholds, per-case tool execution traces, retrieved evidence, hard-rule validation results, and failure diagnostics, enabling regression evaluation against a consistent baseline.

### Judge Model Configuration

By default, the Judge model reuses the following LLM configuration:

- `LLM_API_KEY`
- `LLM_BASE_URL`
- `LLM_MODEL`

A separate Judge model can also be configured through the following environment variables in `.env`:

- `RAGAS_JUDGE_API_KEY`
- `RAGAS_JUDGE_BASE_URL`
- `RAGAS_JUDGE_MODEL`

Before running an evaluation, prepare the evaluation suite and the knowledge base documents referenced by its test cases.

### Evaluation API Example

```http
POST /api/evals/rag/run
Content-Type: application/json

{
  "repo_id": "<repository-uuid>",
  "run_judge": true,
  "top_k": 5,
  "suite_id": "your-evaluation-suite-id"
}
```

The submission endpoint immediately returns a `queued` status and an `eval_id`. ChatAgent execution and RAGAS evaluation continue in the background.

Poll `result.progress` through `GET /api/evals/{eval_id}` to monitor evaluation
