# ReVox Dev Container

This devcontainer bundles **Swift 5.10**, **Node.js 22**, **lcov**, **GitHub CLI**, and the host **`ai-proxy` local relay bridge** so you can run Swift core tests, React/shadcn Webapp Remote development, Vitest coverage, `covpages` report generation, and MCP Pages verification inside one reproducible container.

## Included Ports

| Port | Service |
| --- | --- |
| `5173` | ReVox Webapp Remote (`cd web && npm run dev`) |
| `8080` | Covpages local preview (`npx covpages serve`) |
| `8788` | Host `ai-proxy` local relay (`http://host.docker.internal:8788`) |

## Quick Commands Inside the Container

```bash
# Run Swift core unit tests
cd ios && swift test

# Run Webapp Remote unit tests + V8 LCOV coverage
cd web && npm run test:coverage

# Generate merged LCOV + covpages report + badge.svg
./scripts/coverage.sh

# Start Vite dev server
cd web && npm run dev -- --host 0.0.0.0
```
