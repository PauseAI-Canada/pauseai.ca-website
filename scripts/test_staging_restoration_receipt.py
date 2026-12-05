import unittest
from copy import deepcopy

from staging_restoration_receipt import receipt


class RestorationReceiptTest(unittest.TestCase):
    def setUp(self):
        self.health = {
            "env": "staging", "status": "ok", "database": "ok", "version": "1.2.3",
            "release_id": "pauseai-ca-1.2.3-123", "pipeline_id": "123",
        }
        self.metadata = {"artifacts": [{
            "name": "pauseai-ca-release", "id": 456, "digest": "sha256:" + "a" * 64,
            "expired": False, "expires_at": "2099-01-01T00:00:00Z",
            "workflow_run": {"head_sha": "b" * 40},
        }]}

    def make(self, metadata=None, health=None):
        return receipt(metadata or self.metadata, health or self.health, "1.2.3",
                       "pauseai-ca-1.2.3-123", "b" * 40, "123", "c" * 64)

    def test_current_artifact_receipt_keeps_preservation_and_owner_gates_explicit(self):
        value = self.make()
        self.assertEqual(value["artifact"]["id"], 456)
        self.assertFalse(value["mutation_authorized"])
        self.assertIsNone(value["owner_window"])
        self.assertTrue(value["preservation"]["fresh_database_schema_and_upload_baseline_required"])

    def test_rejects_a_stale_live_release(self):
        health = {**self.health, "release_id": "pauseai-ca-1.2.2-122"}
        with self.assertRaisesRegex(ValueError, "identity"):
            self.make(health=health)

    def test_rejects_an_expired_or_wrong_source_artifact(self):
        for key, value in [("expired", True), ("workflow_run", {"head_sha": "d" * 40})]:
            metadata = deepcopy(self.metadata)
            metadata["artifacts"][0][key] = value
            with self.subTest(key=key), self.assertRaises(ValueError):
                self.make(metadata=metadata)


if __name__ == "__main__":
    unittest.main()
