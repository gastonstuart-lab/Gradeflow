// Model the SDK's FieldValue.serverTimestamp() in REST emulator fixtures.
// Negative timestamp tests must use a raw write, not this helper.
export async function createWithServerTime(base, path, fields, token) {
  const {createdAt: ignored, ...rest} = fields;
  return fetch(`${base}:commit`, {
    method: 'POST',
    headers: {Authorization: `Bearer ${token}`, 'Content-Type': 'application/json'},
    body: JSON.stringify({writes: [{
      update: {name: new URL(base).pathname.replace(/^\/v1\//, '') + '/' + path, fields: rest},
      updateTransforms: [{fieldPath: 'createdAt', setToServerValue: 'REQUEST_TIME'}],
    }]}),
  });
}
