import unittest
from check_secrets import issues


class ReleaseChecks(unittest.TestCase):
    def test_private_files(self):
        for path in (".env", "certs/server.key", "a/registry.json", "app/sign.p12",
                     "../outside", "data/cache.json", "hardware/common/certs.h"):
            with self.subTest(path=path):
                self.assertTrue(list(issues(path, b"")))

    def test_credentials(self):
        for text in ('IAM_' + 'PASSWORD=example', 'RELAY_' + 'TOKEN: test',
                     '"store' + 'Password": "unsafe"', '-----BEGIN ' + 'PRIVATE KEY-----',
                     'github_pat_' + 'x' * 60):
            with self.subTest(kind=text[:3]):
                self.assertTrue(list(issues("config.txt", text.encode())))

    def test_signing(self):
        path = 'software/SmartHome/build-profile.json5'
        self.assertTrue(list(issues(path, b'{"signingConfigs":[{}]}')))
        self.assertFalse(list(issues(path, b'{"signingConfigs":[]}')))

    def test_firmware(self):
        for text in (b'client.setInsecure();', b'Serial.println(value.c_str());'):
            self.assertTrue(list(issues('device.ino', text)))

    def test_placeholders(self):
        self.assertFalse(list(issues(".env.example", b"IAM_PASSWORD=\n")))
        self.assertFalse(list(issues("compose.yml", b"IAM_PASSWORD: ${IAM_PASSWORD}")))


if __name__ == "__main__":
    unittest.main()
