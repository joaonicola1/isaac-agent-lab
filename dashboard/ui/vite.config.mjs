import { defineConfig } from "vite"
import react from "@vitejs/plugin-react"
import tailwindcss from "@tailwindcss/vite"
import { fileURLToPath } from "node:url"

export default defineConfig({
  plugins: [react(), tailwindcss()],
  resolve: { alias: { "@": fileURLToPath(new URL("./src", import.meta.url)) } },
  build: {
    modulePreload: false,
    rollupOptions: {
      output: {
        entryFileNames: "dashboard.js",
        assetFileNames: asset => asset.names.some(name => name.endsWith(".css")) ? "dashboard.css" : "[name]-[hash][extname]",
      },
    },
  },
})
