// https://docs.expo.dev/guides/customizing-metro/
const { getDefaultConfig } = require('expo/metro-config');

const config = getDefaultConfig(__dirname);

// expo-sqlite stores the signed-in session. On the web it runs as a
// WebAssembly module, which Metro must be told to treat as a file to ship.
config.resolver.assetExts.push('wasm');

// Browsers only allow that module's shared memory on pages that send these
// two headers. This applies to the development server.
config.server.enhanceMiddleware = (middleware) => (req, res, next) => {
  res.setHeader('Cross-Origin-Embedder-Policy', 'credentialless');
  res.setHeader('Cross-Origin-Opener-Policy', 'same-origin');
  middleware(req, res, next);
};

module.exports = config;
