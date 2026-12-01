import { test } from '@japa/runner';
import Application from '@ioc:Adonis/Core/Application';
import Service from 'App/Models/Service';
import UserFactory from 'Database/factories/UserFactory';
import crypto from 'node:crypto';
import fs from 'fs-extra';
import path from 'node:path';

function createBasicAuthHeader(email: string, password: string) {
  const legacyPassword = crypto
    .createHash('sha256')
    .update(password)
    .digest('base64');
  return `Basic ${Buffer.from(`${email}:${legacyPassword}`).toString('base64')}`;
}

test.group('API / Service edit icon deletion', () => {
  test('does not delete files outside uploads via iconId traversal', async ({
    client,
    assert,
  }) => {
    const user = await UserFactory.with('services', 1).create();
    const [service] = user.services;
    const canary = Application.tmpPath('canary.txt');
    await fs.outputFile(canary, 'canary');

    const login = await client
      .post('/v1/auth/login')
      .header('Authorization', createBasicAuthHeader(user.email, 'password'));
    const { token } = JSON.parse(login.text());

    // Malicious iconId already stored (e.g. via an older merge or an import)
    service.settings = JSON.stringify({ iconId: '../canary.txt' });
    await service.save();
    const stored = await client
      .put(`/v1/service/${service.serviceId}`)
      .header('Authorization', `Bearer ${token}`)
      .json({ customIcon: 'delete' });
    stored.assertStatus(200);

    // Malicious iconId supplied by the client
    const supplied = await client
      .put(`/v1/service/${service.serviceId}`)
      .header('Authorization', `Bearer ${token}`)
      .json({ customIcon: 'delete', iconId: path.join('..', 'canary.txt') });
    supplied.assertStatus(200);

    // fs.remove is fire-and-forget in the controller; give it a tick
    await new Promise(resolve => setTimeout(resolve, 100));
    assert.isTrue(await fs.pathExists(canary));
    await fs.remove(canary);
  });

  test('ignores server-owned settings on create and edit', async ({
    client,
    assert,
  }) => {
    const user = await UserFactory.create();
    const login = await client
      .post('/v1/auth/login')
      .header('Authorization', createBasicAuthHeader(user.email, 'password'));
    const { token } = JSON.parse(login.text());
    const serverOwned = {
      iconId: 'evil.png',
      customIconVersion: 9,
      iconUrl: 'http://evil',
      hasCustomIcon: true,
      userId: 999,
      id: 'evil',
    };

    const created = await client
      .post('/v1/service')
      .header('Authorization', `Bearer ${token}`)
      .json({ name: 'Test', recipeId: 'test', ...serverOwned });
    created.assertStatus(200);
    const { id } = JSON.parse(created.text()).data;

    const edited = await client
      .put(`/v1/service/${id}`)
      .header('Authorization', `Bearer ${token}`)
      .json({ name: 'Renamed', isMuted: true, ...serverOwned });
    edited.assertStatus(200);

    const service = await Service.findByOrFail('serviceId', id);
    const settings = JSON.parse(service.settings);
    assert.equal(service.userId, user.id);
    assert.isTrue(settings.isMuted);
    assert.equal(settings.name, 'Renamed');
    for (const key of Object.keys(serverOwned)) {
      assert.notProperty(settings, key);
    }
  });
});
