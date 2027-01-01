import BaseSchema from '@ioc:Adonis/Lucid/Schema';

export default class ExpandUsersPassword extends BaseSchema {
  public async up(): Promise<void> {
    this.schema.alterTable('users', table => {
      table.string('password', 254).notNullable().alter();
    });
  }

  public async down(): Promise<void> {
    this.schema.alterTable('users', table => {
      table.string('password', 60).notNullable().alter();
    });
  }
}
