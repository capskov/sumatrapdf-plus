import { join } from "node:path";
import { detectVisualStudio, runLogged, copyDistributionFonts, copyOpenccData, copyOcrSidecar } from "./util";

async function main() {
  const timeStart = performance.now();
  const { msbuildPath } = detectVisualStudio();
  const sln = String.raw`vs2022\SumatraPDF.sln`;
  const outDirArg = process.argv.indexOf("--out-dir");
  const outDir = outDirArg >= 0 && process.argv[outDirArg + 1] ? process.argv[outDirArg + 1] : join("out", "rel64");
  console.log(`release build: ${outDir}`);
  const p = `/p:Configuration=Release;Platform=x64`;
  await runLogged(msbuildPath, [sln, `/t:SumatraPDF`, p, `/m`]);
  copyDistributionFonts(outDir);
  copyOpenccData(outDir);
  copyOcrSidecar(outDir);
  const elapsed = ((performance.now() - timeStart) / 1000).toFixed(1);
  console.log(`build took ${elapsed}s`);
  console.log(join(outDir, "SumatraPDF-Plus.exe"));
}

await main();
