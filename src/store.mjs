import { GetParameterCommand, PutParameterCommand, SSMClient } from '@aws-sdk/client-ssm';

const ssm = new SSMClient({});
const Name = process.env.PARAMETER;

export const store = {
  async read() {
    try {
      const { Parameter } = await ssm.send(new GetParameterCommand({ Name, WithDecryption: true }));
      return JSON.parse(Parameter.Value);
    } catch (error) {
      if (error.name === 'ParameterNotFound') return {};
      throw error;
    }
  },
  write: (keys) => ssm.send(new PutParameterCommand({ Name, Value: JSON.stringify(keys), Type: 'SecureString', Overwrite: true })),
};
