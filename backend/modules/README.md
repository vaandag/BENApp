# BEN API module boundaries

The backend is currently a PHP modular monolith. Keep the public HTTP entry point and existing route contracts stable while extracting business logic into domain modules.

Target modules: World, Memories, Social, Connect, Intelligence and Trust. Shared auth, database, HTTP and security primitives belong in backend core.

Do not split modules into separate deployables or databases as part of this migration. Preserve server-side authorization and run the relevant PHP behavior tests for every extraction.

See [BEN Platform Architecture](../../docs/BEN_PLATFORM_ARCHITECTURE.md).
