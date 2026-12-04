# BEN API module boundaries

The backend is currently a PHP modular monolith. Keep the public HTTP entry point and existing route contracts stable while extracting business logic into domain modules.

Target modules: Identity, World, Memories, Social, Connect, Intelligence and Trust. Shared database, HTTP, token/session and security primitives belong in backend core.

Client-side contracts/adapters do not mean the PHP business logic has already been moved. Do not create empty module folders solely to suggest completion. Extract actual PHP behavior behind one module at a time, with the existing public routes acting as compatibility adapters.

Do not split modules into separate deployables or databases as part of this migration. Preserve server-side authorization and run the relevant PHP behavior tests for every backend extraction.

See [BEN Platform Architecture](../../docs/BEN_PLATFORM_ARCHITECTURE.md).
