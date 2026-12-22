#!/usr/bin/env python3
"""Generate the dependency-free Xcode 27 project. Run from the repository root."""
from pathlib import Path
import hashlib

def ident(name):
    return hashlib.sha1(name.encode()).hexdigest()[:24].upper()

def q(value):
    return '"' + str(value).replace('\\', '\\\\').replace('"', '\\"') + '"'

def encode(value):
    if isinstance(value, dict):
        return '{\n' + '\n'.join(f'{q(k)} = {encode(v)};' for k, v in value.items()) + '\n}'
    if isinstance(value, list):
        return '(' + ', '.join(encode(v) for v in value) + ')'
    return q(value)

objects = {}
def obj(object_name, isa, **values):
    key = ident(object_name)
    objects[key] = dict(isa=isa, **values)
    return key

app_product = obj('app-product', 'PBXFileReference', explicitFileType='wrapper.application', path='Gmail Desktop.app', sourceTree='BUILT_PRODUCTS_DIR')
test_product = obj('test-product', 'PBXFileReference', explicitFileType='wrapper.cfbundle', path='GmailDesktopTests.xctest', sourceTree='BUILT_PRODUCTS_DIR')
config = obj('app-config', 'PBXFileReference', lastKnownFileType='text.xcconfig', path='Configuration/App.xcconfig', sourceTree='<group>')
direct_config = obj('direct-config', 'PBXFileReference', lastKnownFileType='text.xcconfig', path='Configuration/DirectDistribution.xcconfig', sourceTree='<group>')
exception = obj('app-exceptions', 'PBXFileSystemSynchronizedBuildFileExceptionSet', membershipExceptions=['Info.plist','GmailDesktop.entitlements','DirectDistribution.entitlements','Support/GmailDesktop-Bridging-Header.h'], target=ident('app-target'))
app_group = obj('app-group', 'PBXFileSystemSynchronizedRootGroup', exceptions=[exception], explicitFileTypes={}, explicitFolders=[], path='GmailDesktop', sourceTree='<group>')
test_group = obj('test-group', 'PBXFileSystemSynchronizedRootGroup', explicitFileTypes={}, explicitFolders=[], path='GmailDesktopTests', sourceTree='<group>')
products = obj('products', 'PBXGroup', children=[app_product, test_product], name='Products', sourceTree='<group>')
root_group = obj('root-group', 'PBXGroup', children=[app_group,test_group,config,direct_config,products], sourceTree='<group>')

def phases(prefix):
    return [obj(prefix + kind, isa, buildActionMask='2147483647', files=[], runOnlyForDeploymentPostprocessing='0') for kind, isa in [('sources','PBXSourcesBuildPhase'),('frameworks','PBXFrameworksBuildPhase'),('resources','PBXResourcesBuildPhase')]]

def configs(prefix, settings, base=None):
    entries=[]
    for name in ['Debug','Release','DirectDistribution']:
        values=dict(settings)
        values.update({'SWIFT_OPTIMIZATION_LEVEL':'-Onone' if name=='Debug' else '-O','DEBUG_INFORMATION_FORMAT':'dwarf' if name=='Debug' else 'dwarf-with-dsym','ENABLE_TESTABILITY':'YES' if name=='Debug' else 'NO'})
        if name=='Debug': values['SWIFT_ACTIVE_COMPILATION_CONDITIONS']=values.get('SWIFT_ACTIVE_COMPILATION_CONDITIONS','$(inherited)')+' DEBUG'
        args=dict(buildSettings=values, name=name)
        if base: args['baseConfigurationReference']=direct_config if name=='DirectDistribution' else base
        entries.append(obj(prefix+name,'XCBuildConfiguration',**args))
    return obj(prefix+'list','XCConfigurationList',buildConfigurations=entries,defaultConfigurationIsVisible='0',defaultConfigurationName='Release')

app_configs=configs('app', {'PRODUCT_MODULE_NAME':'GmailDesktop','GENERATE_INFOPLIST_FILE':'NO'}, config)
test_configs=configs('test', {'PRODUCT_BUNDLE_IDENTIFIER':'com.twodayslate.GmailDesktopTests','PRODUCT_NAME':'$(TARGET_NAME)','GENERATE_INFOPLIST_FILE':'YES','TEST_HOST':'$(BUILT_PRODUCTS_DIR)/Gmail Desktop.app/Contents/MacOS/Gmail Desktop','BUNDLE_LOADER':'$(TEST_HOST)','SWIFT_VERSION':'6.0','MACOSX_DEPLOYMENT_TARGET':'27.3','SWIFT_OBJC_BRIDGING_HEADER':'GmailDesktop/Support/GmailDesktop-Bridging-Header.h','ENABLE_HARDENED_RUNTIME':'YES','CODE_SIGN_STYLE':'Automatic','ENABLE_PRIVATE_ADAPTIVE_DARK_MODE':'1','SWIFT_ACTIVE_COMPILATION_CONDITIONS':'$(inherited) ADAPTIVE_MODE_$(ENABLE_PRIVATE_ADAPTIVE_DARK_MODE)'})
proxy=obj('test-proxy','PBXContainerItemProxy',containerPortal=ident('project'),proxyType='1',remoteGlobalIDString=ident('app-target'),remoteInfo='GmailDesktop')
dependency=obj('test-dependency','PBXTargetDependency',target=ident('app-target'),targetProxy=proxy)
app_target=obj('app-target','PBXNativeTarget',buildConfigurationList=app_configs,buildPhases=phases('app'),buildRules=[],dependencies=[],fileSystemSynchronizedGroups=[app_group],name='GmailDesktop',productName='Gmail Desktop',productReference=app_product,productType='com.apple.product-type.application')
test_target=obj('test-target','PBXNativeTarget',buildConfigurationList=test_configs,buildPhases=phases('test'),buildRules=[],dependencies=[dependency],fileSystemSynchronizedGroups=[test_group],name='GmailDesktopTests',productName='GmailDesktopTests',productReference=test_product,productType='com.apple.product-type.bundle.unit-test')
project_configs=configs('project', {'SDKROOT':'macosx','CLANG_ENABLE_MODULES':'YES','CLANG_ENABLE_OBJC_ARC':'YES','GCC_C_LANGUAGE_STANDARD':'gnu17','CLANG_WARN_DOCUMENTATION_COMMENTS':'YES','SWIFT_STRICT_CONCURRENCY':'complete','ENABLE_USER_SCRIPT_SANDBOXING':'YES','ALWAYS_SEARCH_USER_PATHS':'NO'})
project=obj('project','PBXProject',attributes={'BuildIndependentTargetsInParallel':'YES','LastUpgradeCheck':'2730','TargetAttributes':{app_target:{'CreatedOnToolsVersion':'27.3'},test_target:{'CreatedOnToolsVersion':'27.3','TestTargetID':app_target}}},buildConfigurationList=project_configs,compatibilityVersion='Xcode 16.0',developmentRegion='en',hasScannedForEncodings='0',knownRegions=['en','Base'],mainGroup=root_group,preferredProjectObjectVersion='77',productRefGroup=products,projectDirPath='',projectRoot='',targets=[app_target,test_target])
path=Path('GmailDesktop.xcodeproj'); path.mkdir(exist_ok=True)
(path/'project.pbxproj').write_text('// !$*UTF8*$!\n'+encode({'archiveVersion':'1','classes':{},'objectVersion':'77','objects':objects,'rootObject':project})+'\n')
schemes=path/'xcshareddata/xcschemes'; schemes.mkdir(parents=True,exist_ok=True)
ref=lambda target, product: f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{ident(target)}" BuildableName="{product}" BlueprintName="{ "GmailDesktop" if target=="app-target" else "GmailDesktopTests" }" ReferencedContainer="container:GmailDesktop.xcodeproj"/>'
app_ref=ref('app-target','Gmail Desktop.app'); test_ref=ref('test-target','GmailDesktopTests.xctest')
(schemes/'GmailDesktop.xcscheme').write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2730" version="1.7">
<BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{app_ref}</BuildActionEntry></BuildActionEntries></BuildAction>
<TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="NO"><CommandLineArguments><CommandLineArgument argument="--demo" isEnabled="YES"/></CommandLineArguments><Testables><TestableReference skipped="NO">{test_ref}</TestableReference></Testables></TestAction>
<LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{app_ref}</BuildableProductRunnable></LaunchAction>
<ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{app_ref}</BuildableProductRunnable></ProfileAction>
<AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
''')
direct_scheme = (schemes/'GmailDesktop.xcscheme').read_text()
for action, configuration in [('LaunchAction','Debug'),('ProfileAction','Release'),('ArchiveAction','Release'),('AnalyzeAction','Debug')]:
    direct_scheme = direct_scheme.replace(f'<{action} buildConfiguration="{configuration}"', f'<{action} buildConfiguration="DirectDistribution"')
(schemes/'GmailDesktopDirect.xcscheme').write_text(direct_scheme)
print('Generated GmailDesktop.xcodeproj')
