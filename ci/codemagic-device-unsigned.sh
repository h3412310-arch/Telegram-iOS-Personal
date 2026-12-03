#!/bin/bash
# Codemagic manual-only device-unsigned build. No signing identity or deployment.
set -euo pipefail
umask 077
cd "${CM_BUILD_DIR:?Missing Codemagic checkout}"
export RUNNER_TEMP="$(mktemp -d "${TMPDIR:-/tmp}/codemagic-horizon.XXXXXX")"
export CM_BUILD_OUTPUT_DIR="${CM_BUILD_OUTPUT_DIR:-$CM_BUILD_DIR/codemagic-output}"
mkdir -p "$CM_BUILD_OUTPUT_DIR"
export GITHUB_STEP_SUMMARY="$RUNNER_TEMP/BUILD-SUMMARY.md"
export GITHUB_RUN_NUMBER="${PROJECT_BUILD_NUMBER:?Missing Codemagic project build number}"
export GITHUB_SHA="$(git rev-parse HEAD)"
export BUILD_MODE=device-unsigned
# GitHub standard profile is independently reviewed from measured run 46799339972:
# xcode-27 arm64, 7 GiB RAM, 45 GiB free. Codemagic defaults remain unchanged.
export HORIZON_RESOURCE_PROFILE="${HORIZON_RESOURCE_PROFILE:-codemagic}"
case "$HORIZON_RESOURCE_PROFILE" in
  codemagic) export HORIZON_BUILD_JOBS=3 ;;
  github-standard)
    test "${GITHUB_ACTIONS:-}" = true
    test "${RUNNER_ENVIRONMENT:-}" = github-hosted
    test "${RUNNER_ARCH:-}" = ARM64
    export HORIZON_BUILD_JOBS=1
    ;;
  *) echo 'STOP: unknown resource profile'; exit 1 ;;
esac
python3 - <<'CM_GATE'
import json,os,pathlib,platform,shutil,subprocess,sys
base='19804a6dc2881c17fde01144703fa2a5c2a096b3'
def ensure_reviewed_ancestor(base):
    # A fetched base object alone does not connect a shallow HEAD to its parents.
    # Deepen the exact checked-out HEAD, never switch/reset it or trust a new tip.
    head = subprocess.check_output(['git', 'rev-parse', 'HEAD'], text=True).strip()
    for deepen in (50, 100, 200, 400, None):
        result = subprocess.run(['git', 'merge-base', '--is-ancestor', base, head],
            stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
        if result.returncode == 0:
            assert subprocess.check_output(['git', 'rev-parse', 'HEAD'], text=True).strip() == head
            print(f'ANCESTRY GATE PASS: fixed base {base} is ancestor of checked-out {head}', flush=True)
            return
        shallow = subprocess.check_output(['git', 'rev-parse', '--is-shallow-repository'], text=True).strip() == 'true'
        if result.returncode not in (1, 128) or not shallow or deepen is None:
            raise SystemExit(f'STOP: fixed reviewed base is not a verified ancestor (git exit {result.returncode}); no audit bypass')
        print(f'ANCESTRY HISTORY: deepening checked-out HEAD by {deepen}; fixed base and source gates unchanged', flush=True)
        subprocess.run(['git', 'fetch', '--no-tags', '--deepen=' + str(deepen), 'origin', head], check=True, timeout=180)
    raise AssertionError('Unreachable ancestry gate state')
ensure_reviewed_ancestor(base)
changed=subprocess.check_output(['git','diff','--name-only',base,'HEAD'],text=True).splitlines()
reviewed = {
    '.gitmodules': '40c628d6cf83557c40687c61aa501e23733862103c2f946a6f1f0c92ce584f8a',
    'CURRENT-CHAT-SAFETY-AUDIT.md': 'b0755519fec2ece26cc92b9e3aeadeba0d9ed4c24c7023c022d8936e7a600282',
    'OPEN_SOURCE_REUSE_AUDIT.md': '15dd290d6d0e7e1a4d286f6bbe0593233da9b7bf571fcd87df65e11262bb858b',
    'PersonalChatGPTTranslation/BUILD': '0a20123f51724d4f68b264e9f909061786b47e342c6e696150fa62f9cb2f2599',
    'PersonalChatGPTTranslation/INTEGRATION.md': 'dc1c6471436d28837419eeb0b90065bbf367e0178419caa7e8a046b17c7377e0',
    'PersonalChatGPTTranslation/Sources/ChatGPTTranslation/Authorization.swift': 'a3b8538a055e844590ba9b3fafee424b405b43cba43403131d731f33354bd260',
    'PersonalChatGPTTranslation/Sources/ChatGPTTranslation/ChatGPTSignInController.swift': 'a2ced06a2722e37cda4cb7a0501bbee5305d0984c71e5500c59610557a672be9',
    'PersonalChatGPTTranslation/Sources/ChatGPTTranslation/Diagnostics.swift': 'd57248598c37e4ea700390fe00afbfab1ec789654a1d2a7326c8d3d5050f9989',
    'PersonalChatGPTTranslation/Sources/ChatGPTTranslation/Presentation.swift': '0ecf0690043fbe1addd6d595da5b6c7e82acf3c0899ad2709f3750005a81cd44',
    'PersonalChatGPTTranslation/Sources/ChatGPTTranslation/Primitives.swift': '2b2bac16650b288e48d1bf67bc07a34f42c01d69a3e76954667716f38526b28b',
    'PersonalChatGPTTranslation/Sources/ChatGPTTranslation/Translation.swift': 'd22659fe8504fac22f4fb79710bc57ee4b203b2254e7e6db5e3eeba098532b73',
    'PersonalChatGPTTranslation/Tests/ChatGPTTranslationTests/AuthorizationTests.swift': '1193bf2fde743e132e0b8e4314614454a93296b221c018777629d885c01b0c07',
    'PersonalChatGPTTranslation/Tests/ChatGPTTranslationTests/CatalogTransportTests.swift': '044ac585944c8a45d1e8e4e55231758fb8791ab857a8b4eb0a4f905a7e6d9bc7',
    'PersonalChatGPTTranslation/Tests/ChatGPTTranslationTests/DiagnosticTests.swift': 'f5301ae6d61ec8bc8745c2989bd7d99f75bbdb63d8f86e988146eca484994cbd',
    'PersonalChatGPTTranslation/Tests/ChatGPTTranslationTests/IntegrationSecurityTests.swift': '21269de86a9c474f0e2457385e8a693206680f463f23272857409c5e555c7e9f',
    'PersonalChatGPTTranslation/Tests/ChatGPTTranslationTests/ModelsPolicyTests.swift': '0875fdd80c345f1b8587d3cfdc08c596e4fd491cbedccefcfd18872e3c1dfd10',
    'PersonalTranslation/BUILD': 'b87c06b88d1aa9ad77ecb0370a04c040fc66cbda40fc13ec249a47724b05f0d9',
    'PersonalTranslation/IMPORT-PROTOCOL-REVIEW.md': '5dbeb45fec7c7844c5bbdac7387a4af3b6b2f452aab581b215530f81e499b939',
    'PersonalTranslation/Package.swift': '81ac0024ccc9e74e7a52c21cc6450f8a341ddc678c9c9f55552f2310a324cbaa',
    'PersonalTranslation/README.md': 'fef0f947b26d6ac65d89fd2d65c9bd8ca3d8bf68b41622faff45a761efaaafba',
    'PersonalTranslation/Sources/ManualAITranslation/BoundedKelivoZIP.swift': 'a1956f770176c94bd2c73f2d0ac48bd7370f5c6bf7c7ec6f71264e84de7bd857',
    'PersonalTranslation/Sources/ManualAITranslation/CodexImportedClient.swift': 'ae58cd33a6e58bb7b1a9a80681c2bde6b43eeaefc1ff2884c6a49ade2bdcddd3',
    'PersonalTranslation/Sources/ManualAITranslation/ImportedRefreshSessions.swift': '992516b4a6268505ce0785b4382770db06f445b2ea8b6de439df2b6ae1197b3d',
    'PersonalTranslation/Sources/ManualAITranslation/ImportedProvidersView.swift': 'c0489277f95c35df13b83316c915034947de7624ab508b5262abf33f1bc43628',
    'PersonalTranslation/Sources/ManualAITranslation/Presentation.swift': '5023c2e660a518825d4373907566bc914417dc722676c99faec6443e3aff0d08',
    'PersonalTranslation/Sources/ManualAITranslation/ProviderImport.swift': '5d2c47c806a13f6a505e8c5c8ad6d15d9888697999093b549dac25779d8702d9',
    'PersonalTranslation/Sources/ManualAITranslation/Translation.swift': 'be8ba6815e789580c4880c1ce6c0df220a7d2f369d9951c3271709ac46d365bf',
    'PersonalTranslation/Tests/ManualAITranslationTests/ProviderImportTests.swift': 'a5e7c9e44e46d45b639004a3c06c3cd6c7c9ca5b57aef2ad7a900df8803530cf',
    'PersonalTranslation/Tests/ManualAITranslationTests/SyntheticImportFixtures.swift': 'e5879176e84bd31b6b8f212919a49d7fb05bef3fdc1b9fe613c7feb9605fc41a',
    'PersonalTranslation/Tests/ManualAITranslationTests/TranslationTests.swift': 'c144caf970846a826b3165ec26aeb05d6577999b08ea2bbfaec1403dd361c590',
    'Resources/Artwork/XiaofeijiCat.svg': '5b501d05b0fac885ee74d1fdded3e49726d796d7c8980bfc869003c2fc856e28',
    'Tests/ChatGPTDiagnostics/test_diagnostics.py': '8bccd13fb93aeeb51f7c10f019323f535a60dd88c930d8f659d144b606617f12',
    'Tests/ChatGPTIntegration/test_integration.py': 'beef650a178b148b62efe8dc5168187436d8edb2e6ea19fbe3e6f963183fe4ac',
    'Tests/ChatGPTModelsRepair/test_models_repair.py': '35ca852d8c858ce171b8d73c39e076f3d433839b070f2097046f6911632c0dfb',
    'Tests/GroupOwnDeletePolicy/test_current_chat_scope.py': '1ed8d7e7617bfb8d423c8d6e2009ae7f9c0ac69a631f4e122e36afcf56bb1c21',
    'Tests/GroupOwnDeletePolicy/test_integration.py': '8a70b132879bf460cb529dfa4ea1ea85dbb9fd3cae00394784b2aaf9376ef4e8',
    'Tests/GroupOwnDeletePolicy/test_ui_compile_contract.py': '00bb54a10c32ca15a6d63d1603b7a8ec3e1838ce763e23a8cf496564f37425b8',
    'Tests/HorizonStartup/test_source.py': '0b365d70b75ef732d202dd733bd712e7a5e461d0c5bc2ef95a70027537783066',
    'Tests/HorizonTransfer/policy_tests.swift': '1ee01aa723570f58b760bfce177216e91de1d0d05c3b960154ae2021acf3818c',
    'Tests/ProviderImport/test_provider_import.py': 'b6aefc9c75dd846c8deb29ee5a0bed780c34a3734ff2cd746d4ae0777aa563ca',
    'Tests/XiaofeijiSettings/test_settings.py': 'a641d138c9c96c3c845b6a7f4f440ab991e74190de43f7e052cd0042014136d2',
    'submodules/SettingsUI/Sources/Language Selection/LocalizationListControllerNode.swift': 'b9e9c18e4ed19b0b3148fd7fc588cb0818db1430237dcc3217cfe28a7cf071d8',
    'submodules/SettingsUI/Sources/Search/SettingsSearchableItems.swift': 'e345e5b25713d0bcecf7fd5d7ba9839ac2fb8ec2a4fa73dbeb14d2274d19bcf4',
    'submodules/SettingsUI/Sources/XiaofeijiSettingsController.swift': '3d047d230e343a8ed485b8780062e7188af73e11fde7645af3c5e05556e8a34a',
    'submodules/TelegramCore/Sources/Network/HorizonTransferPolicy.swift': 'ac08647e0252fa551832c57a3b4d37ff3b0af55571f927f5c67464a3fcabf407',
    'submodules/TelegramCore/Sources/Network/Network.swift': 'f118fe2e9d28ea8702883e75493dad545739873306decf92015f53357b848e93',
    'submodules/TelegramCore/Sources/TelegramEngine/Messages/GroupOwnMessageDeletion.swift': '6593436c8a01706835c3c3cc07264f3129deb4331dd36109f7e2cee60a666650',
    'submodules/TelegramCore/Sources/TelegramEngine/Messages/GroupOwnMessageDeletionPolicy.swift': 'fe122aeccbe1813165e215ce1281df7d80a5a9d3d2d6cecb24b5949f38c71894',
    'submodules/TelegramCore/Sources/TelegramEngine/Messages/Translate.swift': '61b46c0c28d789ed12644846a98ec1da8c795e40b53a2d4b2ff31b9a2f5a1b60',
    'submodules/TelegramCore/Tests/GroupOwnMessageDeletionPolicyTests.swift': '31681bc96f92c4eb13549fb73c2c7f1c9bb82d237814c3f94f5f9b44d8d46eab',
    'submodules/TelegramUI/Components/PeerInfo/PeerInfoScreen/Sources/PeerInfoSettingsItems.swift': 'bcf73ee5e72260a41e06d238a103093112f9374488e879088a36748537b26ab0',
    'submodules/TelegramUI/Components/Wallet/WalletCardComponent/Sources/WalletCardComponent.swift': '7db7cf10edb3bff9118a7a89be829a17c6e4aef8bcda9a00b31abad7f36827b2',
    'submodules/TelegramUI/Components/Wallet/WalletScreen/BUILD': '629f59692d50bd644b163bede56a081f7821fdd1d957d1f84382e716a1f12e8f',
    'submodules/TelegramUI/Components/Wallet/WalletScreen/Sources/WalletScreen.swift': '13514c19c9635845a107f9d1d447981f6454b4af6233ac8d325b9c2c578477db',
    'submodules/TelegramUI/Images.xcassets/Settings/XiaofeijiCat.imageset/Contents.json': '0014ca3315c8e1399a6f596d97fb08f5eed56bd2e94bf948ed53243fb7c2ac41',
    'submodules/TelegramUI/Images.xcassets/Settings/XiaofeijiCat.imageset/XiaofeijiCat@2x.png': 'a07543c2383232b7ed9c639d9b27941c36dacd3dc4d99e66284169266f52d64f',
    'submodules/TelegramUI/Images.xcassets/Settings/XiaofeijiCat.imageset/XiaofeijiCat@3x.png': 'dc6465bcb3551f5bb58cda9bcd34a7a7229ccd3b239c91013819a871824e4b90',
    'submodules/TelegramUI/Sources/ChatController.swift': '40c10b5576810ef058d07daed493666c2908ec6afdceb40d88f4fe2145ddd4c9',
    'submodules/TelegramUI/Sources/ChatControllerContentData.swift': 'e90f39bf06b1a47f33ab8a9252debfc93f7323ebdcc3a0605f0c8295bfad00b6',
    'submodules/TelegramUI/Sources/ChatInterfaceStateContextMenus.swift': 'abd5df262664bfddbf50d64a48ef174a420a7b365d5ce23b971e8d3e7026e55c',
    'submodules/TelegramUI/Sources/GroupOwnMessageDeletionScreen.swift': '7663b137ea0958339a9aebb18fc23a0aa7cd1a71c5d83f2d6b1276110098640e',
    'third-party/td/build-td-bazel.sh': '0f3991455e7c4ad8c52f7d9ac936d53d7217f89b0e8e997ce9a3a6440053755b',
    'PersonalTranslation/ASSISTANT-COMPONENT-REVIEW.md': '15bae639c202791168df17fb90ae15a4b82a6b92f2aba9dd1c2a0ae8fb9157e4',
    'PersonalTranslation/Sources/ManualAITranslation/AssistantChatController.swift': '4a1b0d990a9d0fe4aeba250a4a185f08dd5f8563d5afa82956af8a929bbe223a',
    'PersonalTranslation/Sources/ManualAITranslation/AssistantChatCore.swift': 'bc2f2f0197169c3ca0f132940defa042ab2e0a9853acf0e1c2c6672607b87ffc',
    'PersonalTranslation/Sources/ManualAITranslation/AssistantChatService.swift': '7f6e8cf3f70de0bbe3819c876ef0888cc1b4f5b4181fd26100183601f1c6ab20',
    'PersonalTranslation/Sources/ManualAITranslation/AssistantStreaming.swift': '7e5f9d7b9742099f67229b40884dcd4c4110306304c6391da2653b6b303dcec4',
    'PersonalTranslation/Sources/ManualAITranslation/AssistantTranslationController.swift': '4655b2fb8fc94fcfc3576feca5d992dbf6c533538a8ede6baf3233331c75032e',
    'PersonalTranslation/Tests/ManualAITranslationTests/AssistantChatTests.swift': 'e5601ea233998750e193364bb5e4eaf9526a75b54cbc6f6ada206aefabbd930b',
    'Tests/AssistantChat/test_assistant_chat.py': 'daa2c45fc461a131af6a3e47eec423bc660c3906c84218b2f2eb46fa8e6c0b58',
    'ci/assistant-component-preflight.sh': '8cf2c43a5481b130892dbde13237f675a66f4d16f1243c8fa5142adcb23f970a',
    'submodules/SettingsUI/Sources/AIAssistantNativeController.swift': 'ac81b78d897b52765f12a5cbea03487bc11b9c73eca8979c9c4aa2673c24e06b',
    'PersonalChatGPTTranslation/Sources/ChatGPTTranslation/ImportedAuthDiagnostics.swift': '1fffb678399be90023c01ab6c2d624e9dadf2226698a991afc107c3320bf9a78',
    'PersonalTranslation/MINIS-SOURCE-REUSE.md': '095db0e1c1a7a89446076b7edb3be991e088eddf6f6b607cad66f0677a19fd7d',
    'PersonalTranslation/Sources/ManualAITranslation/CodexAuthorizationFailure.swift': '7661e0ced71fa97c58f1c7de8ef618b05f0041b89aeb33b9c70a9a2bbbea24eb',
    'PersonalTranslation/Sources/ManualAITranslation/MinisAssistantStreamCoalescer.swift': '961de351ca13f8e70e56c9cb19c2969f75237e86b661d3c59a60eda9f355075a',
    'PersonalTranslation/Tests/ManualAITranslationTests/CodexAuthEvidenceTests.swift': '344e1c9fc703876bd04e98553bb64319abb6248fe06b8228a395e6106995faa3',
    'PersonalTranslation/Tests/ManualAITranslationTests/MinisAssistantStreamCoalescerTests.swift': 'b583cb9de35b4510e4cad075ac4cc7e5e207b3d19d98c4d8d3feb7d56aa9a1c5',
    'PersonalTranslation/ThirdParty/Minis/LICENSE': '3972dc9744f6499f0f9b2dbf76696f2ae7ad8af9b23dde66d6af86c9dfb36986',
    'PersonalTranslation/ThirdParty/Minis/UPSTREAM-EXCERPT.swift.txt': '9db1bf91c5edeb637534b71c6eb832610b9c5e520797a90c210d7e113e528ac8',
    'PersonalTranslation/ThirdParty/Minis/manifest.json': 'dc283355f0c5261ceba55416c18a115517d7837ae78c5f75a468f9d073f8b8e1',
    'Tests/ChatGPTDiagnostics/test_build20_auth_contract.py': '77ebbc17ef56f246c093795afdfc12fc4b1efe9552bccb35bac74fe1a8ccbabe',
    'Tests/ProviderImport/test_refresh_cas.py': '4d9423b387e61ec36d88e2513f5b9eb3f26816f72a471daf7f1909f0cebdb6d0',
    'Tests/MinisReuse/.gitignore': '7f00144822f84325ceb13b82fde9c962f3662b5bdb008f88ec8264d33fcd538b',
    'Tests/MinisReuse/results/validation.json': 'd3f3f699ad77f16426f584ca2093147da78138a69d7ecf177455fe4a27d9588a',
    'Tests/MinisReuse/run_swift_synthetic.py': '0e45230a38836725fe4fc6b7d6c1ac51aba8f5d54315a0164617f024636244da',
    'Tests/AssistantChat/test_three_patch_integration.py': 'b5b8619328c32d53ae76b903227a5a2ad2cf7b8d43b29e4dc4353ddedc6be5c7',
    'Tests/LocalAssistantList/README.md': 'f41385249593123daa4f650cbb5532f0cfff19c03c5e3a52745bf5d2a9365657',
    'Tests/LocalAssistantList/test_local_assistant_source.py': '47d04f3d175c25dc781b79e4d51c2f927ebb576d9d0bb41deb09121adafcfcce',
    'submodules/AccountContext/Sources/AccountContext.swift': 'a3cfb6b835930a5ad54648e7eecba18196326d9df02d7849f101c18e50556003',
    'submodules/AccountContext/Sources/LocalAIAssistantBridge.swift': 'dec0da1f2ba4570d7e958a4960f9bf34f9ea7550560686c55bd6ece06f730888',
    'submodules/ChatListUI/Sources/Node/ChatListLocalAssistantItem.swift': '72aca0edc1cf6bff4dab3c7c6fe79252d525fcf3a98403f034d1ffc343093d3d',
    'submodules/ChatListUI/Sources/Node/ChatListNode.swift': '5cbd6b3d19ed17542b1b6722f86069638c23c5de28d204e015dc8ddfa5dc6d5f',
    'submodules/ChatListUI/Sources/Node/ChatListNodeEntries.swift': 'f8b4305e52b5e4e4a23338dab36acd251778ec791b1b48c92d0bec1d692b809a',
    'submodules/ChatListUI/Sources/Node/LocalAssistantListPolicy.swift': 'dc704f852e0a8d0302fa9ac90b166ac6cb87abf92206ef9bd34456fd9a6f29b7',
    'submodules/ChatListUI/Tests/LocalAssistantListTests.swift': '834cafe2310657875dc7c44a0be78509334bf238f61285a29fc81e2943fa4102',
    'submodules/SettingsUI/Sources/LocalAIAssistantFactory.swift': '1169dd4fd8e6c72353ba132125f1d90012b1cac97f500e20fe95304fd3e75bf0',
    'submodules/TelegramUI/Sources/SharedAccountContext.swift': '998a9c6c813c2fae72415d83c0af9a5e4abb30c77c84ca66555d0019de4cb3c0',
    'PersonalTranslation/READONLY-TOOLS-IMPLEMENTATION.md': 'c7a4f749f6d89812442e7eae330f1411f912900d023da3a2382b6e93332b31c7',
    'PersonalTranslation/Sources/ManualAITranslation/AssistantReadOnlyTools.swift': 'beda1345cbbcb6542b6b0ad791f6e3265c810646f0a29a3923c9149c47f69919',
    'PersonalTranslation/Tests/ManualAITranslationTests/AssistantReadOnlyToolTests.swift': 'a9b0eeb0e83b54526dcb9ec2ccd6ae65e65d0ba5c013f5c572d08a64b1656cc4',
    'Tests/AssistantChat/test_readonly_tool_boundaries.py': 'edaf65b9a79c785cb612fadf29811ba4b69aa23870d64b124bfffd3e06f1e5c9',
    'Documentation/AppearanceTools/FROZEN-INTEGRATION.md': 'd6f96ea3bc2e6aeda226347659eeb2a4fef4c44fa0b024bf35b39661efc47230',
    'Documentation/AppearanceTools/INTEGRATION.md': '4662613c8183781d640016ed8f05c60d7ef3ba8c3c2e62ee6b466a62d9245441',
    'Documentation/AppearanceTools/native-adapter.patch': '71e20b2ee5de76da3ca2fc4d4ab525a50f9cb57f59b0bfca4e54e2900d30edde',
    'Documentation/AppearanceTools/trusted-entry.patch': 'c115260e0e97d291be025526bc3f661123d1c1a715f2a3b8c397d7e73b9a1540',
    'PersonalTranslation/Sources/ManualAITranslation/AppearanceToolCapability.swift': '49fef0dff82bfeb3dd84107dcbd4eb5d50cb8ac88777f6f01565fdca4bd2c6ac',
    'PersonalTranslation/Sources/ManualAITranslation/AppearanceUserTaskBridge.swift': '0c12e946def1067fc483f695f633439029f2643ccbafe8021eb2dc58bdf3a352',
    'PersonalTranslation/Tests/ManualAITranslationTests/AppearanceToolCapabilityTests.swift': 'ada3daefa52313069be4fa08a59737601c0d6f6f352a40bba35200946df0a3fa',
    'Tests/AppearanceTools/test_native_integration.py': '413050eed68a3b082af3903beae58f3e02013b95c48e15f78b571632b822c20f',
    'Tests/AppearanceTools/test_source_contracts.py': '374e7f5cd1f0f4b3b8058a09a29c55c059383b96378741ce8c9637f9f640a501',
    'submodules/SettingsUI/Sources/Themes/TelegramAppearanceToolBackend.swift': '5395149ca82c2e004ffdaf9352cce09353bc3e6d89a05405adec8710794308fe',
    'PersonalTranslation/CC-TOOLS-ATTACHMENTS-HANDOFF.md': 'd437f4f6c1670e70df486f4de2dee3860a571d100ee694faff41462e7717f4c0',
    'PersonalTranslation/CC-TOOLS-CONTROLLER-ADAPTER.patch': '071bad1dbaaceef9d51974065c3830b93a7b0ef2fece4129858e053d2a0034ee',
    'PersonalTranslation/Sources/ManualAITranslation/AssistantAttachmentPicker.swift': '7935b07ef521e458ffea0255526163f5b8acd3afe98684711e52aef854f2ddb8',
    'PersonalTranslation/Sources/ManualAITranslation/AssistantAttachmentPreviewController.swift': '101e5cb19ad204d26ea8aa5180d9af384ca4ff41935d678006cf5a5ea95482ac',
    'PersonalTranslation/Sources/ManualAITranslation/AssistantAttachments.swift': '5d7fc8122c9994870ad97d6944748b7467672b90ca08f5724970f099b8fc31fd',
    'PersonalTranslation/Tests/ManualAITranslationTests/AssistantAttachmentTests.swift': '31c99946cb05700d416d19f1add8605a713b6b99bfa4fde1d096c2b44b3c5aab',
    'PersonalTranslation/Tests/ManualAITranslationTests/AssistantChatCompletionToolTests.swift': '7a78cde8c2becf34a9330b3caffad180806184577f2305c42dc8a41143d7c488',
    'PersonalTranslation/Tests/ManualAITranslationTests/KelivoManifestContractTests.swift': '005f7ca876324fa0c09976a36ae41f8e08dce6c493e0d90989a32f35af6c6341',
    'Tests/AssistantChat/test_cc_attachment_boundaries.py': '9b1caa09cba72afd28d867afd18f8caa64438aa0d5728b60c110c0fd7eba9228',
    'Tests/ProviderImport/generate_contract_fixtures.py': 'f911da6407828ced45a5a2e5a67fec2d3f6f1c815f5b95b2deda5884b6bfa993',
    'ci/assistant-component-preflight.sh': '8cf2c43a5481b130892dbde13237f675a66f4d16f1243c8fa5142adcb23f970a',
}

assert set(changed)<= {'codemagic.yaml','ci/codemagic-device-unsigned.sh','ci/verify-pinned-submodules.py'} | set(reviewed), 'Unexpected source changes require review'
import hashlib
for path, digest in reviewed.items():
    assert hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest() == digest, f'Reviewed recovery patch changed: {path}'
v=json.load(open('versions.json'))
x=subprocess.check_output(['xcodebuild','-version'],text=True).splitlines()[0].split()[1]
m=subprocess.check_output(['sw_vers','-productVersion'],text=True).strip()
ram=int(subprocess.check_output(['sysctl','-n','hw.memsize'],text=True))//1024**3
free=shutil.disk_usage('.').free//1024**3
presence={k:bool(os.environ.get(k)) for k in ('TELEGRAM_API_ID','TELEGRAM_API_HASH')}
print(json.dumps(dict(source=os.environ['GITHUB_SHA'],base=base,xcode=x,macos=m,ram_gib=ram,cpu=os.cpu_count(),free_gib=free,bazel=v['bazel'].split(':')[0],secret_presence=presence),sort_keys=True),flush=True)
assert v['xcode']=='27.1' and v['macos']=='27' and v['bazel']=='9.2.0:dd466352a3e4d3581b8898740ee1ff208866ccbe25f8d367c5dcb950219587e6', 'Toolchain lock changed'
assert x==v['xcode'] and m.split('.')[0]==v['macos'] and platform.machine()=='arm64', 'Toolchain mismatch'
profile=os.environ['HORIZON_RESOURCE_PROFILE']
if profile == 'codemagic':
    assert ram>=10 and free>=20, 'Insufficient resources for original Codemagic bounded build'
else:
    # Budget 3 GiB action scheduling, 2 GiB JVM heap, remaining RAM for OS/tools.
    # Keep >=30 GiB initial disk and the unchanged >=12 GiB post-dependency gate.
    assert profile=='github-standard' and ram>=7 and free>=30, 'Insufficient resources for GitHub single-job bounded build'
assert int(os.environ['GITHUB_RUN_NUMBER'])>=18, 'Build number must not regress below 18' 
if not all(presence.values()):
    raise SystemExit('STOP: add TELEGRAM_API_ID and TELEGRAM_API_HASH as Secret variables in Codemagic telegram_build group; no placeholder or credential extraction permitted')
print('FULL BUILD GATE PASS: device-unsigned; profile='+profile+'; jobs='+os.environ['HORIZON_BUILD_JOBS']+'; no signing/deployment',flush=True)
CM_GATE
# Xcode's metal path can be a stub: require a real iPhoneOS AIR compile, not --find.
python3 - <<'METAL_GATE'
import os,pathlib,subprocess,tempfile
sdk=subprocess.check_output(['xcrun','--sdk','iphoneos','--show-sdk-path'],text=True).strip()
platform=subprocess.check_output(['xcrun','--sdk','iphoneos','--show-sdk-platform-path'],text=True).strip()
assert pathlib.Path(sdk).is_dir() and platform.endswith('/iPhoneOS.platform'), 'Expected pinned Xcode iPhoneOS SDK'
with tempfile.TemporaryDirectory(prefix='metal-gate-',dir=os.environ['RUNNER_TEMP']) as tmp:
    source=pathlib.Path(tmp)/'probe.metal'
    air=pathlib.Path(tmp)/'probe.air'
    source.write_text('#include <metal_stdlib>\nusing namespace metal;\nkernel void horizon_probe(device uint *out [[buffer(0)]], uint i [[thread_position_in_grid]]) { out[i] = i; }\n')
    command=['xcrun','--sdk','iphoneos','metal','-target','air64-apple-ios15.0','-isysroot',sdk,'-c',str(source),'-o',str(air)]
    def probe():
        air.unlink(missing_ok=True)
        result=subprocess.run(command,stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,timeout=120)
        if result.returncode == 0 and air.is_file() and air.stat().st_size > 0:
            return True
        print('Metal real-compile probe failed (including possible Xcode stub):',result.stdout,flush=True)
        return False
    if not probe():
        print('Installing missing Apple Metal Toolchain with official xcodebuild component downloader; no login/payment automation',flush=True)
        subprocess.run(['xcodebuild','-downloadComponent','MetalToolchain'],stdin=subprocess.DEVNULL,check=True,timeout=900)
        if not probe():
            # Mount only the selected downloaded official Metal component.
            import re
            info=subprocess.run(['xcodebuild','-showComponent','MetalToolchain'],stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,timeout=120)
            print(info.stdout,flush=True)
            match=re.search(r'^Asset Path:\s*(.+)$',info.stdout,re.MULTILINE)
            root=pathlib.Path('/System/Library/AssetsV2/com_apple_MobileAsset_MetalToolchain')
            candidates=[]
            if match:
                asset=pathlib.Path(match.group(1).strip()).resolve()
                if root.resolve() in asset.parents and asset.is_dir():
                    candidates=sorted(asset.glob('Restore/*.dmg'))
            if len(candidates) != 1:
                raise SystemExit('STOP: selected official Metal component must have exactly one Restore DMG; no guessed toolchain')
            print('Mounting selected Apple Metal component read-only:',candidates[0],flush=True)
            subprocess.run(['hdiutil','attach','-readonly','-nobrowse',str(candidates[0])],stdin=subprocess.DEVNULL,check=True,timeout=180)
            subprocess.run(['xcrun','--kill-cache'],stdin=subprocess.DEVNULL,check=True,timeout=30)
            subprocess.run(['xcodebuild','-showComponent','MetalToolchain'],stdin=subprocess.DEVNULL,check=True,timeout=120)
            if not probe():
                raise SystemExit('STOP: Metal Toolchain cannot compile iPhoneOS AIR after official download and read-only mount; no shader skip or SDK override permitted')
    print('METAL GATE PASS: real iPhoneOS AIR compiled; target air64-apple-ios15.0; selected Xcode/SDK unchanged',flush=True)
METAL_GATE
cc -std=c11 -Wall -Wextra -Werror Tests/HorizonStartup/storage_policy_test.c -o "$RUNNER_TEMP/horizon-storage-test"
"$RUNNER_TEMP/horizon-storage-test"
python3 Tests/HorizonStartup/test_source.py
python3 Tests/HorizonTransfer/test_policy.py
python3 Tests/XiaofeijiSettings/test_settings.py
python3 Tests/ChatGPTIntegration/test_integration.py
python3 Tests/AssistantChat/test_assistant_chat.py
python3 Tests/ChatGPTDiagnostics/test_diagnostics.py
python3 Tests/ChatGPTModelsRepair/test_models_repair.py
python3 Tests/ProviderImport/test_provider_import.py
python3 Tests/GroupOwnDeletePolicy/test_current_chat_scope.py
(cd PersonalTranslation && swift test --parallel && xcodebuild -scheme ManualAITranslation -destination 'generic/platform=iOS Simulator' -derivedDataPath "$RUNNER_TEMP/ManualAITranslationDerived" CODE_SIGNING_ALLOWED=NO build)
sh PersonalChatGPTTranslation/verify-on-macos.sh
python3 Tests/GroupOwnDeletePolicy/test_ui_compile_contract.py
python3 Tests/GroupOwnDeletePolicy/run_tests.py

set -eu
git submodule sync --recursive
git config submodule.submodules/TgVoipWebrtc/tgcalls.url https://github.com/TelegramMessenger/tgcalls.git
# Always complete recursive initialization; an existing clone directory is not a checkout.
# Plain command under set -e: a failed fetch MUST NOT proceed to tests or Bazel.
git submodule update --init --recursive --depth 1 --jobs 3
python3 ci/verify-pinned-submodules.py
python3 - <<'PY'
import shutil
free = shutil.disk_usage('.').free // (1024**3)
print(f'Free disk after dependencies: {free} GiB')
assert free >= 12, 'Less than 12 GiB left for compilation; stopping safely'
PY

set -eu
umask 077
cleanup() {
  rm -f "$RUNNER_TEMP/horizon-configuration.json"
  rm -rf build-input/configuration-repository build-input/configuration-repository-workdir
  # rules_python marks extracted toolchains read-only. Restore owner write
  # permission before removal; preserve the original build exit status.
  if [ -d "$RUNNER_TEMP/horizon-bazel" ]; then
    chmod -R u+w "$RUNNER_TEMP/horizon-bazel" 2>/dev/null || true
    rm -rf "$RUNNER_TEMP/horizon-bazel"
  fi
}
trap 'status=$?; cleanup; exit "$status"' EXIT
python3 - <<'PY'
import json, os, re, sys, time
from types import SimpleNamespace
sys.path.insert(0, 'build-system/Make')
from BazelLocation import locate_bazel
from Make import BazelCommandLine, resolve_configuration
import PostboxImportCheck
api_id = os.environ['TELEGRAM_API_ID']
api_hash = os.environ['TELEGRAM_API_HASH']
if not re.fullmatch(r'[1-9][0-9]*', api_id) or not re.fullmatch(r'[0-9a-fA-F]{32}', api_hash):
    raise SystemExit('Missing or invalid Telegram repository secrets; values are not displayed')
config_path = os.path.join(os.environ['RUNNER_TEMP'], 'horizon-configuration.json')
with open(config_path, 'w') as f:
    json.dump(dict(bundle_id='org.h3412310.horizonchat', api_id=api_id, api_hash=api_hash,
        team_id='3Z4WM6S986', is_internal_build='true', is_appstore_build='false',
        appstore_id='0', app_specific_url_scheme='horizonchat', premium_iap_product_id='',
        enable_siri=False, enable_icloud=False,
        selfsign_app_group_identifier="group.c62c547e05ec8894.2"), f)
if PostboxImportCheck.run(os.getcwd()) != 0:
    raise SystemExit('Postbox import precheck failed')
bazel = locate_bazel(os.getcwd(), None, None)  # Exact versions.json version + SHA256.
command = BazelCommandLine(bazel, False, False, os.path.join(os.environ['RUNNER_TEMP'], 'horizon-bazel'))
# Upstream build CLI does not expose disableProvisioningProfiles for build;
# its BazelCommandLine implementation does. No signing/account operation occurs.
resolve_configuration(os.getcwd(), command, SimpleNamespace(configurationPath=config_path,
    gitCodesigningRepository=None, codesigningInformationPath=None, xcodeManagedCodesigning=True), None)
mode = os.environ.get('BUILD_MODE', 'simulator')
if mode not in ('simulator', 'device-analysis', 'device-unsigned'):
    raise SystemExit('Invalid build mode')
command.set_configuration('debug_arm64' if mode.startswith('device-') else 'debug_sim_arm64')
command.set_disable_provisioning_profiles()
command.set_build_number(int(os.environ['GITHUB_RUN_NUMBER']))
command.set_custom_target('//Telegram:Telegram')
def invoke_timed(stage):
    started = time.monotonic()
    print(f'BUILD STAGE START: {stage}; profile={os.environ["HORIZON_RESOURCE_PROFILE"]}; jobs={os.environ["HORIZON_BUILD_JOBS"]}', flush=True)
    try:
        command.invoke_build()
    finally:
        print(f'BUILD STAGE END: {stage}; elapsed_seconds={time.monotonic() - started:.1f}', flush=True)
command.common_args = [a for a in command.common_args if a != '--verbose_failures']
command.common_build_args += ['--jobs='+os.environ['HORIZON_BUILD_JOBS'],
    '--local_resources=memory=3072' if os.environ['HORIZON_RESOURCE_PROFILE']=='github-standard' else '--local_resources=memory=HOST_RAM*.65',
    '--features=apple.skip_codesign_simulator_bundles', '--noverbose_failures']
if os.environ['HORIZON_RESOURCE_PROFILE']=='github-standard':
    command.common_debug_args = ['--@build_bazel_rules_swift//swift:copt="-j"',
        '--@build_bazel_rules_swift//swift:copt="1"']
    # set_configuration copies the driver options, so refresh after setting -j1.
    command.set_configuration('debug_arm64' if mode.startswith('device-') else 'debug_sim_arm64')
    assert command.configuration_args[-2:] == command.common_debug_args, 'Swift concurrency options were not applied'
    original_startup_args = command.get_startup_bazel_arguments
    command.get_startup_bazel_arguments = lambda: original_startup_args() + ['--host_jvm_args=-Xmx2048m']
if mode.startswith('device-'):
    # CI-only unsigned archive opt-in. Keep normal device signing checks intact.
    # The upstream codesigning_args and codesigning_command both return early
    # for disable_legacy_signing, including imported/nested frameworks.
    import hashlib, pathlib, subprocess
    rules = pathlib.Path('build-system/bazel-rules/rules_apple')
    assert subprocess.check_output(['git', '-C', str(rules), 'rev-parse', 'HEAD'], text=True).strip() == '485016eb5b0948cc17307064e7977a6d68e94046'
    path = rules / 'apple/internal/ios_rules.bzl'
    original = path.read_text()
    assert hashlib.sha256(original.encode()).hexdigest() == 'b6776b1c10a2c965f01259dd95ebe1b045afc5e22b3446b8ae81d44f11c3a7da', 'Pinned rule changed; review required'
    before = '    if platform_prerequisites.platform.is_device:\n        processor_partials.append(\n            partials.provisioning_profile_partial('
    after = '    if (platform_prerequisites.platform.is_device and\n        not ("horizon.unsigned_device_archive" in features and\n             "disable_legacy_signing" in features)):\n        processor_partials.append(\n            partials.provisioning_profile_partial('
    assert original.count(before) == 6, 'Unexpected provisioning partial call sites'
    path.write_text(original.replace(before, after))
    print('CI-only unsigned iOS provisioning embedding opt-in applied at six audited call sites; no profile is supplied or fabricated')
    command.common_build_args += ['--features=disable_legacy_signing',
        '--features=horizon.unsigned_device_archive']
    if mode == 'device-analysis':
        command.common_build_args += ['--nobuild']
    else:
        # Analysis gate must pass on this exact source/configuration before compile.
        command.common_build_args += ['--nobuild']
        invoke_timed('device-analysis')
        command.common_build_args.remove('--nobuild')
        # Compile the actual UI module (including the production deletion screen)
        # before application assembly. This is not the Foundation-only policy test.
        # Explicit iPhoneOS platform/CPU are required for a top-level swift_library;
        # the application normally supplies these through its Apple transition.
        print('UI COMPILE GATE START: real TelegramUI, iPhoneOS arm64; dependencies may take time', flush=True)
        ui_args = ['--platforms=@build_bazel_apple_support//platforms:ios_arm64',
            '--cpu=ios_arm64', '--apple_platform_type=ios', '--ios_minimum_os=15.0']
        command.set_custom_target('//submodules/TelegramUI:TelegramUI')
        command.common_build_args += ui_args
        invoke_timed('production-TelegramUI')
        del command.common_build_args[-len(ui_args):]
        command.set_custom_target('//Telegram:Telegram')
        print('UI COMPILE GATE PASS: actual production TelegramUI compiled; full application archive still required', flush=True)
# No remote/disk-cache service, no subcommand dump, no configuration upload.
invoke_timed('full-Telegram-archive')
if mode == 'device-analysis':
    with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as f:
        f.write('## Unsigned device analysis passed\n\n'
                '`//Telegram:Telegram`, `debug_arm64`, disableProvisioningProfiles + '
                '`disable_legacy_signing`, `--nobuild`. No device code was compiled; '
                'no IPA was produced, signed or uploaded. Full device compilation and signing remain unverified.\n')
PY
python3 - <<'PY'
import os, pathlib, plistlib, zipfile
if os.environ.get('BUILD_MODE') == 'device-analysis':
    raise SystemExit(0)
archive = pathlib.Path('bazel-bin/Telegram/Telegram.ipa')
assert archive.is_file(), 'Full application archive was not produced'
if os.environ.get('BUILD_MODE') == 'device-unsigned':
    import hashlib, shutil, struct, subprocess, tempfile
    checked = 0
    with zipfile.ZipFile(archive) as z, tempfile.TemporaryDirectory() as temp:
        names = z.namelist()
        assert not any(n.endswith('.mobileprovision') for n in names), 'Unexpected embedded provisioning profile'
        main = plistlib.loads(z.read('Payload/Telegram.app/Info.plist'))
        assert main['CFBundleIdentifier'] == 'org.h3412310.horizonchat'
        assert main['CFBundleDisplayName'] == '小飞机', 'Incorrect visible application name'
        for name in names:
            if name.endswith(('.app/Info.plist', '.appex/Info.plist')):
                info = plistlib.loads(z.read(name))
                if 'CFBundleExecutable' in info:
                    assert info.get('HorizonAppGroupIdentifier') == 'group.c62c547e05ec8894.2', 'Missing selfsign group configuration'
                    assert info.get('CFBundleSupportedPlatforms') == ['iPhoneOS'], 'Non-device embedded application'
                    assert info['CFBundleIdentifier'].startswith('org.h3412310.horizonchat'), 'Unexpected embedded application identifier'
            if name.endswith('/'):
                continue
            data = z.read(name)
            if data[:4] != b'\xcf\xfa\xed\xfe':
                assert data[:4] not in (b'\xca\xfe\xba\xbe', b'\xbe\xba\xfe\xca', b'\xfe\xed\xfa\xce', b'\xce\xfa\xed\xfe'), 'Unexpected non-arm64 or fat Mach-O'
                continue
            magic, cpu, subtype, kind, ncmds, size, flags, reserved = struct.unpack_from('<8I', data)
            assert cpu == 0x0100000c, 'Non-arm64 Mach-O'
            offset, device = 32, False
            for _ in range(ncmds):
                cmd, length = struct.unpack_from('<II', data, offset)
                assert length >= 8 and offset + length <= len(data)
                if cmd == 0x32:
                    assert struct.unpack_from('<I', data, offset + 8)[0] == 2, 'Non-iOS Mach-O platform'
                    device = True
                if cmd == 0x25:
                    device = True
                offset += length
            assert device, 'Missing iPhoneOS Mach-O deployment platform'
            path = pathlib.Path(temp) / 'check-binary'
            path.write_bytes(data)
            signature = subprocess.run(['codesign', '-dv', str(path)], capture_output=True, text=True)
            details = signature.stdout + signature.stderr
            assert 'Authority=' not in details, 'Developer-signed binary in unsigned archive'
            assert signature.returncode == 0 or 'not signed at all' in details, 'Unable to inspect signature'
            assert signature.returncode != 0 or 'Signature=adhoc' in details, 'Unexpected non-ad-hoc signature'
            checked += 1
    assert checked > 0, 'No device Mach-O executable validated'
    output = pathlib.Path(os.environ['CM_BUILD_OUTPUT_DIR'])
    output.mkdir(exist_ok=True)
    target = output / 'HorizonChat-unsigned-arm64.ipa'
    # Never mutate source ZipInfo: ZipFile.open uses its compression/CRC metadata.
    # Debug Bazel IPAs can contain ZIP_STORED members; interpreting those as
    # DEFLATE produced zlib.error despite the source passing the checks above.
    import copy
    pending = target.with_suffix('.ipa.partial')
    target.unlink(missing_ok=True)
    pending.unlink(missing_ok=True)
    try:
        with zipfile.ZipFile(archive) as source, zipfile.ZipFile(pending, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=6, allowZip64=True) as dest:
            assert source.testzip() is None, 'Source IPA CRC integrity failed'
            source_items = source.infolist()
            assert len({item.filename for item in source_items}) == len(source_items), 'Duplicate source IPA members'
            for item in source_items:
                output_item = copy.copy(item)  # Preserve modes/symlinks, timestamps and extra fields.
                output_item.compress_type = zipfile.ZIP_DEFLATED
                with source.open(item) as src, dest.open(output_item, 'w', force_zip64=True) as dst:
                    shutil.copyfileobj(src, dst, 1024*1024)
        assert pending.stat().st_size < 500_000_000, 'Deflated IPA still exceeds conservative 500 MB artifact limit'
        with zipfile.ZipFile(archive) as source, zipfile.ZipFile(pending) as result:
            assert result.testzip() is None, 'Deflated IPA CRC integrity failed'
            assert source.namelist() == result.namelist(), 'Repacked IPA member list changed'
            for item in source.infolist():
                packed = result.getinfo(item.filename)
                assert (item.file_size, item.CRC, item.external_attr) == (packed.file_size, packed.CRC, packed.external_attr), 'Repacked IPA content or permissions changed'
                with source.open(item) as src, result.open(packed) as dst:
                    while True:
                        chunk = src.read(1024*1024)
                        assert chunk == dst.read(1024*1024), 'Repacked IPA bytes changed'
                        if not chunk:
                            break
        pending.replace(target)  # Publish only a closed, fully verified archive.
    finally:
        pending.unlink(missing_ok=True)
    digest = hashlib.sha256(target.read_bytes()).hexdigest()
    with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as f:
        f.write(f'## Unsigned iPhoneOS arm64 archive validated\n\nSource: `{os.environ["GITHUB_SHA"]}`. Checked {checked} arm64 iPhoneOS Mach-O files and embedded app identifiers. No provisioning profile or developer identity used. Linker ad-hoc signatures may remain; this is NOT a signed installable IPA.\n\nSHA256: `{digest}`. Only the deflated IPA is retained under the Codemagic personal account retention policy; no raw configuration, caches, dSYMs or profiles. Compiled Telegram API identity is inherently extractable from any binary.\n')
    raise SystemExit(0)
with zipfile.ZipFile(archive) as z:
    info = plistlib.loads(z.read('Payload/Telegram.app/Info.plist'))
    assert info['CFBundleIdentifier'] == 'org.h3412310.horizonchat'
    assert info.get('CFBundleSupportedPlatforms') == ['iPhoneSimulator'], 'Not a simulator baseline'
    assert 'Payload/Telegram.app/Telegram' in z.namelist(), 'Main executable absent'
with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as f:
    f.write('## Full Telegram simulator baseline compiled\n\n'
            'Target: `//Telegram:Telegram`, `debug_sim_arm64`, including the TelegramUI dependency on ManualAITranslation.\n\n'
            'Custom bundle: `org.h3412310.horizonchat`. This is NOT a device IPA and is NOT installable on an iPhone. '
            'No binary, raw configuration, dSYM, cache or Release is uploaded. '
            'Simulator archive is temporary; compiled Telegram API identity is inherently extractable from a binary.\n\n'
            'A device build still requires suitable profiles/certificates for the custom app and extensions. '
            'No Apple account changes were made. Horizon Chat display name/icon remain follow-up work before distribution.\n')
PY


cp "$GITHUB_STEP_SUMMARY" "$CM_BUILD_OUTPUT_DIR/BUILD-SUMMARY.md"
