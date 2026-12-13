// This destructive fixture may only run against explicitly selected local emulators.
export function participationEmulatorConfig(env = process.env) {
  const project = env.GRADEFLOW_EMULATOR_PROJECT || 'demo-gradeflow-v2-staging';
  if (project !== 'demo-gradeflow-v2-staging') {
    throw new Error('Participation regression requires the fixed demo project');
  }
  function endpoint(value, fallback) {
    const url = new URL(value?.includes('://') ? value : `http://${value || fallback}`);
    if (url.protocol !== 'http:' || url.hostname !== '127.0.0.1' ||
        !url.port || url.username || url.password || url.pathname !== '/' ||
        url.search || url.hash) {
      throw new Error('Participation regression requires explicit IPv4 loopback HTTP endpoints');
    }
    return url.origin;
  }
  return {
    project,
    auth: endpoint(env.FIREBASE_AUTH_EMULATOR_HOST || env.AUTH_EMULATOR_HOST, '127.0.0.1:9099'),
    firestore: endpoint(env.FIRESTORE_EMULATOR_HOST, '127.0.0.1:8180'),
    functions: endpoint(env.FUNCTIONS_EMULATOR_HOST, '127.0.0.1:5001'),
  };
}
