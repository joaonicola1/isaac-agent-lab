import { readFile, writeFile, rename } from "node:fs/promises"

for (const filename of ["dashboard.js", "dashboard.css", "index.html"]) {
  const compiled = await readFile(new URL("./dist/" + filename, import.meta.url));
  const target = new URL("../" + filename, import.meta.url);
  const temporary = new URL("../" + filename + ".build.tmp", import.meta.url);
  await writeFile(temporary, compiled);
  await rename(temporary, target);
}
