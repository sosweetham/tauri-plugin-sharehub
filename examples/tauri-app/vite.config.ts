import { defineConfig } from "vite";

// Allow connecting from a phone on the LAN during `tauri [ios|android] dev`.
const host = process.env.TAURI_DEV_HOST;

// https://vitejs.dev/config/
export default defineConfig({
  // Prevent Vite from clobbering Rust's compiler output.
  clearScreen: false,
  server: {
    port: 1420,
    strictPort: true,
    host: host || false,
    hmr: host
      ? {
          protocol: "ws",
          host,
          port: 1421,
        }
      : undefined,
    watch: {
      // Tauri builds the Rust side; don't reload the frontend for it.
      ignored: ["**/src-tauri/**"],
    },
  },
});
