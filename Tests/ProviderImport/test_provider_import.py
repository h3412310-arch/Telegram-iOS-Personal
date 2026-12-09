#!/usr/bin/env python3
"""Linux source/fixture gates only; real Swift/XCTest/iOS compilation is mandatory in CI."""
import pathlib,re,base64,zipfile,io,json,unittest,hashlib
R=pathlib.Path(__file__).resolve().parents[2]
S=R/'PersonalTranslation/Sources/ManualAITranslation'
class ProviderImportSourceTests(unittest.TestCase):
 def test_synthetic_fixture_decodes_actual_kelivo_shape(self):
  f=(R/'PersonalTranslation/Tests/ManualAITranslationTests/SyntheticImportFixtures.swift').read_text()
  raw=base64.b64decode(re.search(r'static let good = "([^"]+)"',f)[1])
  with zipfile.ZipFile(io.BytesIO(raw)) as z:
   self.assertEqual(set(z.namelist()),{'settings.json','manifest.json'})
   root=json.loads(z.read('settings.json')); configs=json.loads(root['provider_configs_v1'])
   self.assertEqual(len(configs),6)
   self.assertTrue(all(v['apiKey'].startswith('synthetic-') for v in configs.values()))
 def test_archive_safety_is_explicit(self):
  s=(S/'BoundedKelivoZIP.swift').read_text()
  for pin in ['2_097_152','0x06054b50','0x02014b50','0x04034b50','result[name] == nil','packed) * 100','Z_STREAM_END','stream.total_in','crc32','regions.contains','sorted.first?.0 == 0']:
   self.assertIn(pin,s)
 def test_protocol_authority_and_no_fallback(self):
  s=(S/'CodexImportedClient.swift').read_text()
  for pin in ['https://auth.openai.com/oauth/token',r'/models?client_version=\(Self.clientVersion)','ChatGPT-Account-Id','/responses','"store": false','"stream": p.wire == .codex','inFlight.insert','ResponsesSSE.translation','recordFailure(error)']:
   self.assertIn(pin,s)
  self.assertNotIn('HTTPCookieStorage',s); self.assertNotIn('while ',s)
  p=(S/'ProviderImport.swift').read_text()
  for pin in ['oauth_provenance','oauth != "chatgpt"','try reject(.unknownOAuth)','try reject(.nativeProtocol)','try reject(.customRouting)','maximumBytes: 131072','preview.providers.map(\\.metadata)']:
   self.assertIn(pin,p)
 def test_files_preview_confirmation_and_multiple_persisted_models(self):
  s=(S/'ImportedProvidersView.swift').read_text()
  for pin in ['UIDocumentPickerViewController(forOpeningContentTypes: [.json, .zip], asCopy: true)', 'securityScoped' if False else 'startAccessingSecurityScopedResource','尚未保存','确认本机保存','store.accept(pending)','ForEach(store.providers)','provider.selectedModel = model','ChatGPTDiagnosticsView','preview = nil']:
   self.assertIn(pin,s)
  p=(S/'Presentation.swift').read_text()
  self.assertIn('AITranslationSettingsView',p)
  self.assertIn('ImportedProvidersView()',p)
  self.assertNotIn('ManualTranslationView',p)
 def test_native_copy_reader_stage_and_privacy_contract(self):
  s=(S/'ImportedProvidersView.swift').read_text()
  for pin in ['NSFileCoordinator(filePresenter: nil)', 'InputStream(url: readableURL)', 'maximum + 1 - bytes.count', 'DispatchQueue.global(qos: .userInitiated)', 'DispatchQueue.main.async', 'generation == importGeneration', 'providerImportPickerPresented', 'providerImportSelected', 'providerImportCancelled', 'providerImportReadStart', 'providerImportReadSucceeded', 'providerImportParseStart', 'removeSandboxImportCopy', 'interactiveDismissDisabled']:
   self.assertIn(pin,s)
  for forbidden in ['.mappedIfSafe', '.fileSizeKey', 'localizedDescription', 'print(', 'URLSession']:
   self.assertNotIn(forbidden,s)
  t=(R/'PersonalTranslation/Tests/ManualAITranslationTests/ProviderImportTests.swift').read_text()
  for pin in ['testNativeCopyReaderSyntheticJSONAndZIPWithoutSecurityScope', 'testNativeReaderFailureCategoriesAndBoundedRead', 'not-a-backup.ipa', 'large.zip', 'unknown.json']:
   self.assertIn(pin,t)
 def test_shared_diagnostics_cross_module_visibility(self):
  s=(R/'PersonalChatGPTTranslation/Sources/ChatGPTTranslation/Presentation.swift').read_text()
  self.assertIn('public struct ChatGPTDiagnosticsView: View',s)
  shared=s.split('public struct ChatGPTDiagnosticsView: View',1)[1].split('private struct ChatGPTDiagnosticsRoot',1)[0]
  self.assertIn('public init(diagnostics: SIWCDiagnostics, additionalReport: String = "")',shared)
  self.assertIn('public var body: some View',shared)
  self.assertIn('.fileExporter(',shared)
  self.assertNotIn('struct ChatGPTDiagnosticsView', (S/'ImportedProvidersView.swift').read_text())
 def test_saved_endpoint_and_model_override_contract_regression(self):
  s=(S/'ProviderImport.swift').read_text()
  self.assertIn('endpoint: savedBase + path',s)
  self.assertNotIn('isBaseURL: true',s)
  for pin in ['modelOverride["apiModelId"]','modelOverride["headers"]','modelOverride["body"]','modelOverride["oauthProtocol"]','try reject(.modelRouting)','for id in models']:
   self.assertIn(pin,s)
  f=(R/'PersonalTranslation/Tests/ManualAITranslationTests/SyntheticImportFixtures.swift').read_text()
  raw=base64.b64decode(re.search(r'static let reuseContracts = "([^"]+)"',f)[1])
  with zipfile.ZipFile(io.BytesIO(raw)) as z:
   self.assertEqual(set(z.namelist()),{'settings.json','manifest.json'})
   root=json.loads(z.read('settings.json')); configs=json.loads(root['provider_configs_v1'])
   self.assertEqual(len(configs),11)
   self.assertTrue(all(v['apiKey'].startswith('synthetic-') for v in configs.values()))
   self.assertTrue(all(v['baseUrl'].startswith('https://synthetic.invalid') for v in configs.values()))
   self.assertEqual(configs['alias']['modelOverrides']['synthetic-model']['apiModelId'],'synthetic-upstream')
  t=(R/'PersonalTranslation/Tests/ManualAITranslationTests/ProviderImportTests.swift').read_text()
  self.assertIn('testKelivoSavedEndpointsAndModelRoutingContracts',t)
  self.assertIn('p.skipped[.modelRouting], 4',t)
 def test_synthetic_descriptor_contract_and_fixed_diagnostics(self):
  f=(R/'PersonalTranslation/Tests/ManualAITranslationTests/SyntheticImportFixtures.swift').read_text()
  for name in ['descriptor45','extendedZIP']:
   raw=base64.b64decode(re.search(r'static let '+name+r' = "([^"]+)"',f)[1])
   with zipfile.ZipFile(io.BytesIO(raw)) as z:
    self.assertIsNone(z.testzip())
    settings=z.getinfo('settings.json')
    self.assertEqual(settings.extract_version,45)
    self.assertEqual(settings.flag_bits,0x808)
  s=(S/'BoundedKelivoZIP.swift').read_text()
  for pin in ['SIWCArchiveFailure','0x08074b50','fail(.descriptor)','fail(.crc)','fail(.zip64)','checkExtra','names.insert','total <= maximum']:
   self.assertIn(pin,s)
  d=(R/'PersonalChatGPTTranslation/Sources/ChatGPTTranslation/Diagnostics.swift').read_text()
  for pin in ['SIWCImportedProtocol','SIWCImportedAuth','SIWCImportedEndpoint','SIWCImportSkipReason','archive_reason=','authorization_present=','authentication_required']:
   self.assertIn(pin,d)
 def test_v3_synthetic_inventory_matches_every_actual_file(self):
  f=(R/'PersonalTranslation/Tests/ManualAITranslationTests/SyntheticImportFixtures.swift').read_text()
  for name in ['good','reuseContracts','descriptor45','extendedZIP']:
   raw=base64.b64decode(re.search(r'static let '+name+r' = "([^"]+)"',f)[1])
   with zipfile.ZipFile(io.BytesIO(raw)) as z:
    self.assertIsNone(z.testzip())
    manifest=json.loads(z.read('manifest.json'))
    self.assertEqual(manifest['format'],'kelivo-backup')
    self.assertEqual(manifest['formatVersion'],3)
    self.assertEqual(manifest['minimumReadableFormatVersion'],3)
    actual={i.filename:{'bytes':i.file_size,'sha256':hashlib.sha256(z.read(i)).hexdigest()} for i in z.infolist() if not i.is_dir() and i.filename!='manifest.json'}
    self.assertEqual(manifest['entries'],actual)
 def test_manifest_validation_and_credential_schema_are_explicit(self):
  s=(S/'BoundedKelivoZIP.swift').read_text()
  for pin in ['validateManifest(result["manifest.json"]!', 'version > 3 && minimum == nil', 'version == 2 && manifest["entries"] == nil', 'CFBooleanGetTypeID()', 'Set(entries.keys) == Set(inventory.keys)', 'integer(entry["bytes"]) == actual.bytes', 'digest == actual.sha256', 'kind == "settings-only" || kind == "sqlite"']:
   self.assertIn(pin,s)
  p=(S/'ProviderImport.swift').read_text()
  self.assertIn('let value = raw["oauthProvider"], !(value is NSNull), !(value is String)',p)
  self.assertIn('let value = root["auth_mode"], !(value is NSNull), !(value is String)',p)
  swift=(R/'PersonalTranslation/Tests/ManualAITranslationTests/KelivoManifestContractTests.swift').read_text()
  for pin in ['testV2LegacyMissingInventoryAndV3Integrity','testVersionsAreExplicitNotGreaterThanTwoWildcard','testCRCValidButManifestTamperingIsRejected','testOAuthMappingAndUnsupportedProtocolsHaveFixedReasons','preview.skipped[.unknownOAuth], 3','preview.skipped[.invalidEndpoint], 2','entryChanges: change']:
   self.assertIn(pin,swift)
if __name__=='__main__': unittest.main()
