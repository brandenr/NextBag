"""Exercise destination selection without requiring Xcode or simulator names."""

import json
import subprocess
import unittest
from unittest.mock import patch

from select_simulator import resolve_simulator, select_simctl_simulator, select_simulator


class SelectSimulatorTests(unittest.TestCase):
    def test_selects_latest_available_iphone_and_ignores_unusable_destinations(self):
        destinations = """
Available destinations for the "BrickRebuild" scheme:
{ platform:iOS Simulator, id:dvtdevice-placeholder, name:Any iOS Simulator Device }
{ platform:iOS, id:11111111-1111-1111-1111-111111111111, OS:27.0, name:iPhone Physical }
{ platform:iOS Simulator, id:22222222-2222-2222-2222-222222222222, OS:18.5, name:iPhone Old }
{ platform:iOS Simulator, id:33333333-3333-3333-3333-333333333333, OS:26.4, name:iPhone First }
{ platform:iOS Simulator, id:44444444-4444-4444-4444-444444444444, OS:26.5, name:iPhone New }
{ platform:iOS Simulator, id:55555555-5555-5555-5555-555555555555, OS:27.0, name:iPad New }
{ platform:visionOS Simulator, id:66666666-6666-6666-6666-666666666666, OS:27.0, name:Apple Vision Pro }
Ineligible destinations for the "BrickRebuild" scheme:
{ platform:iOS Simulator, id:77777777-7777-7777-7777-777777777777, OS:28.0, name:iPhone Unavailable }
"""
        self.assertEqual(select_simulator(destinations), "44444444-4444-4444-4444-444444444444")

    def test_supports_new_xcode_headings_and_ipad_only_installations(self):
        destinations = """
Destinations compatible with the "BrickRebuild" scheme:
{ platform:iOS Simulator, arch:arm64, id:11111111-1111-1111-1111-111111111111, OS:27.0, name:iPad Future }
Destinations incompatible with the "BrickRebuild" scheme:
{ platform:iOS Simulator, id:22222222-2222-2222-2222-222222222222, OS:28.0, name:iPhone Unavailable }
"""
        self.assertEqual(select_simulator(destinations), "11111111-1111-1111-1111-111111111111")

    def test_rejects_placeholder_old_runtime_and_error(self):
        for destination in [
            "{ platform:iOS Simulator, id:placeholder, name:Any iOS Simulator Device }",
            "{ platform:iOS Simulator, id:11111111-1111-1111-1111-111111111111, OS:18.5, name:iPhone Old }",
            "{ platform:iOS Simulator, id:11111111-1111-1111-1111-111111111111, OS:26.4, name:iPhone Broken, error:unavailable }",
        ]:
            with self.subTest(destination=destination), self.assertRaisesRegex(ValueError, "No available"):
                select_simulator("Available destinations for the scheme:\n" + destination)

    def test_missing_destinations_fails_clearly(self):
        with self.assertRaisesRegex(ValueError, "No available"):
            select_simulator("xcodebuild: error: scheme not found")


class SimctlFallbackTests(unittest.TestCase):
    placeholder = ('Available destinations for the "BrickRebuild" scheme:\n'
                   '{ platform:iOS Simulator, id:placeholder, name:Any iOS Simulator Device }')

    @staticmethod
    def device(number, name="iPhone Test", available=True, device_type="iPhone-17-Pro"):
        return {"udid": f"{number:08d}-1111-1111-1111-111111111111",
                "name": name, "isAvailable": available,
                "deviceTypeIdentifier": f"com.apple.CoreSimulator.SimDeviceType.{device_type}"}

    def test_filters_and_ranks_available_devices(self):
        payload = {"devices": {
            "com.apple.CoreSimulator.SimRuntime.iOS-18-5": [self.device(9)],
            "com.apple.CoreSimulator.SimRuntime.tvOS-28-0": [self.device(9)],
            "com.apple.CoreSimulator.SimRuntime.iOS-26-4": [self.device(8)],
            "com.apple.CoreSimulator.SimRuntime.iOS-26-5": [
                self.device(1), self.device(2), self.device(9, available=False),
                self.device(9, name="iPhone Impostor", device_type="Apple-Watch-Series-11-46mm"),
                {"name": "iPhone Missing ID", "isAvailable": True,
                 "deviceTypeIdentifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro"}],
            "com.apple.CoreSimulator.SimRuntime.iOS-27-0": [self.device(9, name="iPad Test", device_type="iPad-Pro-13-inch-M5-16GB")],
        }}
        self.assertEqual(select_simctl_simulator(payload), self.device(2)["udid"])

    def test_ipad_only_installation(self):
        self.assertEqual(select_simctl_simulator({"devices": {
            "com.apple.CoreSimulator.SimRuntime.iOS-27-0": [self.device(1, "QA Tablet", device_type="iPad-Pro-13-inch-M5-16GB")]
        }}), self.device(1)["udid"])

    def test_custom_names_preserve_family_preference(self):
        phone = self.device(1, name="QA Phone")
        tablet = self.device(9, name="iPhone Misleading", device_type="iPad-Pro-13-inch-M5-16GB")
        self.assertEqual(select_simctl_simulator({"devices": {
            "com.apple.CoreSimulator.SimRuntime.iOS-26-5": [phone],
            "com.apple.CoreSimulator.SimRuntime.iOS-27-0": [tablet],
        }}), phone["udid"])

    def test_missing_or_unknown_device_type_is_not_inferred_from_name(self):
        for device_type in [None, "com.apple.CoreSimulator.SimDeviceType.Apple-Watch", "iPhone"]:
            device = self.device(1)
            if device_type is None:
                del device["deviceTypeIdentifier"]
            else:
                device["deviceTypeIdentifier"] = device_type
            with self.subTest(device_type=device_type), self.assertRaisesRegex(ValueError, "No available"):
                select_simctl_simulator({"devices": {
                    "com.apple.CoreSimulator.SimRuntime.iOS-27-0": [device]
                }})

    @patch("select_simulator.subprocess.run")
    def test_placeholder_queries_simctl(self, run):
        run.return_value.stdout = json.dumps({"devices": {
            "com.apple.CoreSimulator.SimRuntime.iOS-26-5": [self.device(1, name="QA Phone")]
        }})
        self.assertEqual(resolve_simulator(self.placeholder), self.device(1)["udid"])
        run.assert_called_once_with(
            ["xcrun", "simctl", "list", "devices", "available", "-j"],
            check=True, capture_output=True, text=True, timeout=30)

    @patch("select_simulator.subprocess.run")
    def test_scheme_destination_prevents_fallback(self, run):
        destination = ('Available destinations for the scheme:\n'
                       '{ platform:iOS Simulator, id:11111111-1111-1111-1111-111111111111, '
                       'OS:26.4, name:iPhone Test }')
        self.assertEqual(resolve_simulator(destination), "11111111-1111-1111-1111-111111111111")
        run.assert_not_called()

    @patch("select_simulator.subprocess.run")
    def test_empty_old_unavailable_or_invalid_inventory_names_both_sources(self, run):
        for payload in [
            {"devices": {}},
            {"devices": {"com.apple.CoreSimulator.SimRuntime.iOS-18-5": [self.device(1)]}},
            {"devices": {"com.apple.CoreSimulator.SimRuntime.iOS-26-5": [self.device(1, available=False)]}},
            {},
        ]:
            run.return_value.stdout = json.dumps(payload)
            with self.subTest(payload=payload), self.assertRaisesRegex(
                ValueError, "xcodebuild -showdestinations.*xcrun simctl"
            ):
                resolve_simulator(self.placeholder)
        run.return_value.stdout = "invalid JSON"
        with self.assertRaisesRegex(ValueError, "Fallback failed"):
            resolve_simulator(self.placeholder)

    @patch("select_simulator.subprocess.run")
    def test_command_failures_are_actionable(self, run):
        for error in [FileNotFoundError("xcrun missing"),
                      subprocess.CalledProcessError(1, "xcrun"),
                      subprocess.TimeoutExpired("xcrun", 30)]:
            run.side_effect = error
            with self.subTest(error=error), self.assertRaisesRegex(
                ValueError, "xcodebuild -showdestinations.*xcrun simctl"
            ):
                resolve_simulator(self.placeholder)


if __name__ == "__main__":
    unittest.main()
