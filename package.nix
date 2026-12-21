{
  lib,
  buildNpmPackage,
  fetchFromGitHub,
  makeWrapper,
  nodejs_24,
  prisma-engines_6,
  geist-font,
}:
buildNpmPackage (finalAttrs: {
  pname = "readmeabook";
  version = "1.4.0";

  src = fetchFromGitHub {
    owner = "kikootwo";
    repo = "ReadMeABook";
    rev = "82e895dfd1b1760ccfeecd048446e58bedb80a56";
    hash = "sha256-JPiVWFT/J9Z2uSZk/vqSwun0zVjFkKR2nGK5z9GMbww=";
  };

  nodejs = nodejs_24;
  npmDepsHash = "sha256-UHUuHaDo+Uiwemh02IlY7z1TDOQ7qnxvo6ewVg3UG3c=";

  nativeBuildInputs = [makeWrapper];

  env = {
    PRISMA_QUERY_ENGINE_LIBRARY = "${prisma-engines_6}/lib/libquery_engine.node";
    PRISMA_SCHEMA_ENGINE_BINARY = "${prisma-engines_6}/bin/schema-engine";
    PRISMA_ENGINES_CHECKSUM_IGNORE_MISSING = "1";
    # Only used by prisma generate at build time
    DATABASE_URL = "postgresql://dummy:dummy@localhost:5432/dummy";
    NEXT_TELEMETRY_DISABLED = "1";
    TURBOPACK = "0";
    NEXT_PUBLIC_APP_VERSION = finalAttrs.version;
    NEXT_PUBLIC_GIT_COMMIT = finalAttrs.src.rev;
  };

  # next/font/google downloads at build time; use the nixpkgs Geist fonts instead
  postPatch = ''
    mkdir -p src/app/fonts
    cp "${geist-font}/share/fonts/truetype/Geist[wght].ttf" src/app/fonts/Geist.ttf
    cp "${geist-font}/share/fonts/truetype/GeistMono[wght].ttf" src/app/fonts/GeistMono.ttf
    substituteInPlace src/app/layout.tsx \
      --replace-fail 'import { Geist, Geist_Mono } from "next/font/google";' \
        'import localFont from "next/font/local";' \
      --replace-fail 'Geist({' 'localFont({ src: "./fonts/Geist.ttf", weight: "100 900",' \
      --replace-fail 'Geist_Mono({' 'localFont({ src: "./fonts/GeistMono.ttf", weight: "100 900",'
    sed -i '/subsets: \["latin"\],/d' src/app/layout.tsx
  '';

  buildPhase = ''
    runHook preBuild
    ./node_modules/.bin/prisma generate
    npm run build
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    app=$out/share/readmeabook
    mkdir -p $app $out/bin
    cp -r .next/standalone/. $app/
    cp -r .next/static $app/.next/static
    cp -r public prisma scripts package.json $app/
    mkdir -p $app/src/generated
    cp -r src/generated/prisma $app/src/generated/prisma
    # Mount point for a writable cache (Next writes here at runtime)
    rm -rf $app/.next/cache
    mkdir -p $app/.next/cache

    makeWrapper ${lib.getExe nodejs_24} $out/bin/readmeabook \
      --chdir $app \
      --add-flags $app/server.js \
      --set NODE_ENV production \
      --set NEXT_TELEMETRY_DISABLED 1 \
      --set PRISMA_QUERY_ENGINE_LIBRARY "${prisma-engines_6}/lib/libquery_engine.node"
    runHook postInstall
  '';

  meta = {
    description = "Audiobook request and library management";
    homepage = "https://github.com/kikootwo/ReadMeABook";
    license = lib.licenses.agpl3Only;
    mainProgram = "readmeabook";
  };
})
