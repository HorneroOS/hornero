module hornero_core

import os
import x.json2

// Canonical Verified Application Store Engine (`horneroctl store`).
//
// Pure domain logic: loads the canonical catalog (`catalog/apps.v1.json` via
// HORNERO_APP_CATALOG -> $XDG_DATA_HOME/hornero/catalog/apps.v1.json ->
// /usr/share/hornero/catalog/apps.v1.json -> repo fallback -> embedded),
// enforces policy gates, executes safe literal-argv backend operations, and
// manages declarative manifests & onboarding queues.

const embedded_app_catalog_json = $embed_file('../../../catalog/apps.v1.json').to_string()

pub struct StoreSource {
pub:
	backend               string
	provenance            string
	package_id            string
	remote                string
	verified              bool
	maintainer            string
	signature_available   bool
	update_mechanism      string
	scope                 string
	sandboxed             bool
	recommended_reason    string
	recommended_reason_es string
}

pub struct StoreApp {
pub:
	id                       string
	name                     string
	aliases                  []string
	summary                  string
	summary_es               string
	description              string
	description_es           string
	category                 string
	tags                     []string
	collections              []string
	profiles                 []string
	featured                 bool
	priority                 int
	publisher                string
	homepage                 string
	repository               string
	support_url              string
	icon                     string
	license                  string
	is_open_source           bool
	pricing                  string
	requires_account         bool
	architectures            []string
	wayland_support          string
	gpu_requirement          string
	hardware_notes           string
	stability                string
	status                   string
	recommended_source       string
	sources                  []StoreSource
	permissions_note         string
	known_limitations        string
	last_verified            string
	deprecated               bool
	launcher_managed         bool
	requires_launcher        string
	anti_cheat_provider      string
	anti_cheat_linux_support string
	proprietary_consent_req  bool
}

pub struct StoreCategory {
pub:
	id             string
	name           string
	name_es        string
	description    string
	description_es string
	icon           string
	order          int
}

pub struct StoreCollection {
pub:
	id             string
	name           string
	name_es        string
	description    string
	description_es string
	icon           string
	apps           []string
}

pub struct StoreProfile {
pub:
	id                 string
	name               string
	name_es            string
	description        string
	description_es     string
	apps               []string
	proprietary_opt_in []string
}

pub struct AppCatalog {
pub:
	api_version    string
	kind           string
	schema_version int
	verified_at    string
	categories     []StoreCategory
	collections    []StoreCollection
	profiles       []StoreProfile
	apps           []StoreApp
	source_path    string
}

pub struct StoreAppView {
pub:
	id                       string
	name                     string
	summary                  string
	summary_es               string
	category                 string
	featured                 bool
	publisher                string
	icon                     string
	license                  string
	is_open_source           bool
	status                   string
	stability                string
	recommended_source       string
	installed                bool
	installed_via            string
	policy_allowed           bool
	policy_reason            string
	launcher_managed         bool
	requires_launcher        string
	anti_cheat_provider      string
	anti_cheat_linux_support string
	proprietary_consent_req  bool
	sources                  []StoreSource
}

pub struct StoreCategorySummary {
pub:
	id      string
	name    string
	name_es string
	icon    string
	order   int
	count   int
}

pub struct StoreCollectionSummary {
pub:
	id           string
	name         string
	name_es      string
	description  string
	icon         string
	count        int
	preview_apps []string
}

pub struct StoreProfileSummary {
pub:
	id                       string
	name                     string
	name_es                  string
	description              string
	app_count                int
	proprietary_opt_in_count int
	installed_count          int
}

pub struct StoreSearchOptions {
pub:
	query            string
	category         string
	backend          string
	verified_only    bool
	open_source_only bool
}

pub struct StoreListOptions {
pub:
	category   string
	collection string
	profile    string
	featured   bool
	limit      int
}

pub struct StoreInstallOptions {
pub:
	id                 string
	source             string
	scope              string
	accept_proprietary bool
	allow_aur          bool
	dry_run            bool
	yes                bool
}

pub struct StoreRemoveOptions {
pub:
	id      string
	source  string
	dry_run bool
	yes     bool
}

pub struct StoreUpdateOptions {
pub:
	id      string
	all     bool
	backend string
	dry_run bool
	yes     bool
}

pub struct StoreManifestDoc {
pub:
	api_version string @[json: 'apiVersion']
	kind        string
	schema      int @[json: 'schemaVersion']
	policy      StorePolicyDisk
	apps        []string
}

pub struct StoreQueueItem {
pub:
	id      string
	backend string
}

pub struct StoreQueueDoc {
pub mut:
	items []StoreQueueItem
}

fn j_str(m map[string]json2.Any, key string) string {
	val := m[key] or { return '' }
	if val is json2.Null {
		return ''
	}
	return val.str()
}

fn j_bool(m map[string]json2.Any, key string) bool {
	val := m[key] or { return false }
	return val.bool()
}

fn j_int(m map[string]json2.Any, key string) int {
	val := m[key] or { return 0 }
	return val.int()
}

fn j_str_list(m map[string]json2.Any, key string) []string {
	val := m[key] or { return []string{} }
	if val !is []json2.Any {
		return []string{}
	}
	mut out := []string{}
	for item in val.as_array() {
		out << item.str()
	}
	return out
}

// resolve_app_catalog_path locates the catalog JSON on disk, or returns 'embedded'.
pub fn resolve_app_catalog_path() string {
	env := os.getenv('HORNERO_APP_CATALOG').trim_space()
	if env.len > 0 {
		return env
	}
	xdg := os.join_path(resolve_paths().data_dir, 'hornero', 'catalog', 'apps.v1.json')
	if os.is_file(xdg) {
		return xdg
	}
	sys := '/usr/share/hornero/catalog/apps.v1.json'
	if os.is_file(sys) {
		return sys
	}
	mut dir := os.getwd()
	for _ in 0 .. 5 {
		candidate := os.join_path(dir, 'catalog', 'apps.v1.json')
		if os.is_file(candidate) {
			return candidate
		}
		parent := os.dir(dir)
		if parent == dir || parent.len == 0 {
			break
		}
		dir = parent
	}
	return 'embedded'
}

// load_app_catalog loads and parses the canonical verified application catalog.
pub fn load_app_catalog() !AppCatalog {
	path := resolve_app_catalog_path()
	raw := if path == 'embedded' {
		embedded_app_catalog_json
	} else {
		os.read_file(path) or { return error('cannot read app catalog ${path}: ${err.msg()}') }
	}
	return parse_app_catalog(raw, path)
}

pub fn parse_app_catalog(raw string, source_path string) !AppCatalog {
	decoded := json2.decode[json2.Any](raw) or {
		return error('invalid app catalog JSON (${source_path}): ${err.msg()}')
	}
	root := decoded.as_map()
	api_ver := j_str(root, 'apiVersion')
	kind := j_str(root, 'kind')
	schema_ver := j_int(root, 'schemaVersion')
	if api_ver != 'hornero.os/v1' || kind != 'ApplicationCatalog' || schema_ver != 1 {
		return error('unsupported app catalog envelope: ${api_ver} ${kind} v${schema_ver}')
	}
	mut categories := []StoreCategory{}
	if cats_any := root['categories'] {
		for item in cats_any.as_array() {
			m := item.as_map()
			categories << StoreCategory{
				id:             j_str(m, 'id')
				name:           j_str(m, 'name')
				name_es:        j_str(m, 'name_es')
				description:    j_str(m, 'description')
				description_es: j_str(m, 'description_es')
				icon:           j_str(m, 'icon')
				order:          j_int(m, 'order')
			}
		}
	}
	mut collections := []StoreCollection{}
	if cols_any := root['collections'] {
		for item in cols_any.as_array() {
			m := item.as_map()
			collections << StoreCollection{
				id:             j_str(m, 'id')
				name:           j_str(m, 'name')
				name_es:        j_str(m, 'name_es')
				description:    j_str(m, 'description')
				description_es: j_str(m, 'description_es')
				icon:           j_str(m, 'icon')
				apps:           j_str_list(m, 'apps')
			}
		}
	}
	mut profiles := []StoreProfile{}
	if profs_any := root['profiles'] {
		for item in profs_any.as_array() {
			m := item.as_map()
			profiles << StoreProfile{
				id:                 j_str(m, 'id')
				name:               j_str(m, 'name')
				name_es:            j_str(m, 'name_es')
				description:        j_str(m, 'description')
				description_es:     j_str(m, 'description_es')
				apps:               j_str_list(m, 'apps')
				proprietary_opt_in: j_str_list(m, 'proprietaryOptIn')
			}
		}
	}
	mut apps := []StoreApp{}
	if apps_any := root['apps'] {
		for item in apps_any.as_array() {
			m := item.as_map()
			mut srcs := []StoreSource{}
			if srcs_any := m['sources'] {
				for sitem in srcs_any.as_array() {
					sm := sitem.as_map()
					srcs << StoreSource{
						backend:               j_str(sm, 'backend')
						provenance:            j_str(sm, 'provenance')
						package_id:            j_str(sm, 'package_id')
						remote:                j_str(sm, 'remote')
						verified:              j_bool(sm, 'verified')
						maintainer:            j_str(sm, 'maintainer')
						signature_available:   j_bool(sm, 'signature_available')
						update_mechanism:      j_str(sm, 'update_mechanism')
						scope:                 j_str(sm, 'scope')
						sandboxed:             j_bool(sm, 'sandboxed')
						recommended_reason:    j_str(sm, 'recommended_reason')
						recommended_reason_es: j_str(sm, 'recommended_reason_es')
					}
				}
			}
			mut ac_provider := ''
			mut ac_support := ''
			if ac_any := m['anti_cheat'] {
				if ac_any is map[string]json2.Any {
					acm := ac_any.as_map()
					ac_provider = j_str(acm, 'provider')
					ac_support = j_str(acm, 'linux_support')
				}
			}
			mut consent_req := !j_bool(m, 'is_open_source')
			if pc_any := m['proprietary_consent'] {
				if pc_any is map[string]json2.Any {
					pcm := pc_any.as_map()
					consent_req = j_bool(pcm, 'required')
				}
			}
			apps << StoreApp{
				id:                       j_str(m, 'id')
				name:                     j_str(m, 'name')
				aliases:                  j_str_list(m, 'aliases')
				summary:                  j_str(m, 'summary')
				summary_es:               j_str(m, 'summary_es')
				description:              j_str(m, 'description')
				description_es:           j_str(m, 'description_es')
				category:                 j_str(m, 'category')
				tags:                     j_str_list(m, 'tags')
				collections:              j_str_list(m, 'collections')
				profiles:                 j_str_list(m, 'profiles')
				featured:                 j_bool(m, 'featured')
				priority:                 j_int(m, 'priority')
				publisher:                j_str(m, 'publisher')
				homepage:                 j_str(m, 'homepage')
				repository:               j_str(m, 'repository')
				support_url:              j_str(m, 'support_url')
				icon:                     j_str(m, 'icon')
				license:                  j_str(m, 'license')
				is_open_source:           j_bool(m, 'is_open_source')
				pricing:                  j_str(m, 'pricing')
				requires_account:         j_bool(m, 'requires_account')
				architectures:            j_str_list(m, 'architectures')
				wayland_support:          j_str(m, 'wayland_support')
				gpu_requirement:          j_str(m, 'gpu_requirement')
				hardware_notes:           j_str(m, 'hardware_notes')
				stability:                j_str(m, 'stability')
				status:                   j_str(m, 'status')
				recommended_source:       j_str(m, 'recommended_source')
				sources:                  srcs
				permissions_note:         j_str(m, 'permissions_note')
				known_limitations:        j_str(m, 'known_limitations')
				last_verified:            j_str(m, 'last_verified')
				deprecated:               j_bool(m, 'deprecated')
				launcher_managed:         j_bool(m, 'launcher_managed')
				requires_launcher:        j_str(m, 'requires_launcher')
				anti_cheat_provider:      ac_provider
				anti_cheat_linux_support: ac_support
				proprietary_consent_req:  consent_req
			}
		}
	}
	return AppCatalog{
		api_version:    api_ver
		kind:           kind
		schema_version: schema_ver
		verified_at:    j_str(root, 'verifiedAt')
		categories:     categories
		collections:    collections
		profiles:       profiles
		apps:           apps
		source_path:    source_path
	}
}

pub fn find_catalog_app(cat AppCatalog, id string) ?StoreApp {
	q := id.trim_space().to_lower()
	for a in cat.apps {
		if a.id == q {
			return a
		}
	}
	for a in cat.apps {
		if q in a.aliases {
			return a
		}
	}
	return none
}

fn select_source(app StoreApp, requested string) !StoreSource {
	if app.sources.len == 0 {
		return error('application "${app.id}" has no installable sources (${app.status})')
	}
	target := if requested.len > 0 { requested } else { app.recommended_source }
	for s in app.sources {
		if s.backend == target {
			return s
		}
	}
	available := app.sources.map(it.backend).join(', ')
	return error('source "${target}" not available for "${app.id}" (available: ${available})')
}

fn build_app_view(app StoreApp, snap StoreInstalledSnapshot, pol StorePolicy) StoreAppView {
	installed, via := app_install_status(app, snap)
	mut allowed := false
	mut reason := 'no installable sources'
	if src := select_source(app, '') {
		allowed, reason = evaluate_store_policy(app, src, pol, false, false)
	}
	return StoreAppView{
		id:                       app.id
		name:                     app.name
		summary:                  app.summary
		summary_es:               app.summary_es
		category:                 app.category
		featured:                 app.featured
		publisher:                app.publisher
		icon:                     app.icon
		license:                  app.license
		is_open_source:           app.is_open_source
		status:                   app.status
		stability:                app.stability
		recommended_source:       app.recommended_source
		installed:                installed
		installed_via:            via
		policy_allowed:           allowed
		policy_reason:            reason
		launcher_managed:         app.launcher_managed
		requires_launcher:        app.requires_launcher
		anti_cheat_provider:      app.anti_cheat_provider
		anti_cheat_linux_support: app.anti_cheat_linux_support
		proprietary_consent_req:  app.proprietary_consent_req
		sources:                  app.sources
	}
}

pub fn store_search_result(opts StoreSearchOptions) CommandResult {
	cmd := 'store search'
	cat := load_app_catalog() or { return fail_result(cmd, err.msg()) }
	snap := detect_installed_snapshot()
	pol := load_store_policy()
	q := opts.query.trim_space().to_lower()

	mut views := []StoreAppView{}
	for a in cat.apps {
		if opts.category.len > 0 && a.category != opts.category {
			continue
		}
		if opts.open_source_only && !a.is_open_source {
			continue
		}
		if opts.backend.len > 0 && !a.sources.any(it.backend == opts.backend) {
			continue
		}
		if opts.verified_only && !a.sources.any(it.verified) {
			continue
		}
		if q.len > 0 {
			haystack := '${a.id} ${a.name} ${a.summary} ${a.aliases.join(' ')} ${a.tags.join(' ')}'.to_lower()
			if !haystack.contains(q) {
				continue
			}
		}
		views << build_app_view(a, snap, pol)
	}
	mut lines := []string{}
	for v in views {
		badge := if v.installed {
			'[installed:${v.installed_via}]'
		} else {
			'[${v.recommended_source}]'
		}
		lines << '${v.id:-26s}  ${v.name:-28s}  ${badge}  ${v.summary}'
	}
	if views.len == 0 {
		lines << 'No matching applications found.'
	}
	return ok_result(cmd, lines.join('\n'), {
		'query': opts.query
		'count': views.len.str()
		'apps':  json2.encode(views, escape_unicode: true)
	})
}

pub fn store_list_result(opts StoreListOptions) CommandResult {
	cmd := 'store list'
	cat := load_app_catalog() or { return fail_result(cmd, err.msg()) }
	snap := detect_installed_snapshot()
	pol := load_store_policy()

	mut col_apps := []string{}
	mut filter_col := false
	if opts.collection.len > 0 {
		filter_col = true
		for c in cat.collections {
			if c.id == opts.collection {
				col_apps = c.apps.clone()
				break
			}
		}
		if col_apps.len == 0 {
			return fail_result(cmd, 'unknown collection: ${opts.collection}')
		}
	}

	mut prof_apps := []string{}
	mut filter_prof := false
	if opts.profile.len > 0 {
		filter_prof = true
		for p in cat.profiles {
			if p.id == opts.profile {
				prof_apps << p.apps
				prof_apps << p.proprietary_opt_in
				break
			}
		}
		if prof_apps.len == 0 {
			return fail_result(cmd, 'unknown profile: ${opts.profile}')
		}
	}

	mut matched := []StoreAppView{}
	for a in cat.apps {
		if opts.category.len > 0 && a.category != opts.category {
			continue
		}
		if opts.featured && !a.featured {
			continue
		}
		if filter_col && a.id !in col_apps {
			continue
		}
		if filter_prof && a.id !in prof_apps {
			continue
		}
		matched << build_app_view(a, snap, pol)
	}
	total := matched.len
	if opts.limit > 0 && matched.len > opts.limit {
		matched = matched[..opts.limit]
	}
	mut lines := []string{}
	for v in matched {
		lines << '${v.id:-26s}  ${v.name:-28s}  ${v.category:-16s}  ${v.recommended_source}'
	}
	if matched.len == 0 {
		lines << 'No applications matched the filters.'
	}
	return ok_result(cmd, lines.join('\n'), {
		'count': matched.len.str()
		'total': total.str()
		'apps':  json2.encode(matched, escape_unicode: true)
	})
}

pub fn store_show_result(id string) CommandResult {
	cmd := 'store show'
	cat := load_app_catalog() or { return fail_result(cmd, err.msg()) }
	app := find_catalog_app(cat, id) or {
		return fail_result(cmd, 'application not found in catalog: ${id}')
	}
	snap := detect_installed_snapshot()
	pol := load_store_policy()
	view := build_app_view(app, snap, pol)
	mut lines := [
		'${app.name} (${app.id})',
		'  Category:    ${app.category}',
		'  Publisher:   ${app.publisher}',
		'  License:     ${app.license} (open_source=${app.is_open_source})',
		'  Status:      ${app.status} (${app.stability})',
		'  Installed:   ${view.installed}${if view.installed {
			' via ' + view.installed_via
		} else {
			''
		}}',
		'  Recommended: ${app.recommended_source}',
		'  Homepage:    ${app.homepage}',
		'  Summary:     ${app.summary}',
		'  Sources:',
	]
	for s in app.sources {
		lines << '    - ${s.backend} (${s.provenance}, verified=${s.verified}): ${s.package_id} — ${s.recommended_reason}'
	}
	if app.launcher_managed && app.requires_launcher.len > 0 {
		lines << '  Launcher:    ${app.requires_launcher} (launcher-managed)'
	}
	if app.anti_cheat_provider.len > 0 {
		lines << '  Anti-Cheat:  ${app.anti_cheat_provider} (${app.anti_cheat_linux_support})'
	}
	if app.known_limitations.len > 0 {
		lines << '  Notes:       ${app.known_limitations}'
	}
	return ok_result(cmd, lines.join('\n'), {
		'id':                       app.id
		'installed':                view.installed.str()
		'installed_via':            view.installed_via
		'policy_allowed':           view.policy_allowed.str()
		'policy_reason':            view.policy_reason
		'launcher_managed':         app.launcher_managed.str()
		'requires_launcher':        app.requires_launcher
		'anti_cheat_provider':      app.anti_cheat_provider
		'anti_cheat_linux_support': app.anti_cheat_linux_support
		'proprietary_consent_req':  app.proprietary_consent_req.str()
		'app':                      json2.encode(view, escape_unicode: true)
	})
}

pub fn store_categories_result() CommandResult {
	cmd := 'store categories'
	cat := load_app_catalog() or { return fail_result(cmd, err.msg()) }
	mut summaries := []StoreCategorySummary{}
	mut lines := []string{}
	for c in cat.categories {
		count := cat.apps.filter(it.category == c.id).len
		summaries << StoreCategorySummary{
			id:      c.id
			name:    c.name
			name_es: c.name_es
			icon:    c.icon
			order:   c.order
			count:   count
		}
		lines << '${c.id:-16s}  (${count:3d})  ${c.name}'
	}
	return ok_result(cmd, lines.join('\n'), {
		'count':      summaries.len.str()
		'categories': json2.encode(summaries, escape_unicode: true)
	})
}

pub fn store_collections_result() CommandResult {
	cmd := 'store collections'
	cat := load_app_catalog() or { return fail_result(cmd, err.msg()) }
	mut summaries := []StoreCollectionSummary{}
	mut lines := []string{}
	for c in cat.collections {
		preview := if c.apps.len > 5 { c.apps[..5] } else { c.apps.clone() }
		summaries << StoreCollectionSummary{
			id:           c.id
			name:         c.name
			name_es:      c.name_es
			description:  c.description
			icon:         c.icon
			count:        c.apps.len
			preview_apps: preview
		}
		lines << '${c.id:-26s}  (${c.apps.len:2d})  ${c.name} — ${preview.join(', ')}'
	}
	return ok_result(cmd, lines.join('\n'), {
		'count':       summaries.len.str()
		'collections': json2.encode(summaries, escape_unicode: true)
	})
}

pub fn store_profiles_result() CommandResult {
	cmd := 'store profiles'
	cat := load_app_catalog() or { return fail_result(cmd, err.msg()) }
	snap := detect_installed_snapshot()
	mut summaries := []StoreProfileSummary{}
	mut lines := []string{}
	for p in cat.profiles {
		mut installed_cnt := 0
		mut all_ids := p.apps.clone()
		all_ids << p.proprietary_opt_in
		for aid in all_ids {
			if app := find_catalog_app(cat, aid) {
				inst, _ := app_install_status(app, snap)
				if inst {
					installed_cnt++
				}
			}
		}
		summaries << StoreProfileSummary{
			id:                       p.id
			name:                     p.name
			name_es:                  p.name_es
			description:              p.description
			app_count:                p.apps.len
			proprietary_opt_in_count: p.proprietary_opt_in.len
			installed_count:          installed_cnt
		}
		lines << '${p.id:-24s}  apps=${p.apps.len:2d}  opt-in=${p.proprietary_opt_in.len:2d}  installed=${installed_cnt:2d}  ${p.name}'
	}
	return ok_result(cmd, lines.join('\n'), {
		'count':    summaries.len.str()
		'profiles': json2.encode(summaries, escape_unicode: true)
	})
}

pub fn store_profile_show_result(id string) CommandResult {
	cmd := 'store profile-show'
	cat := load_app_catalog() or { return fail_result(cmd, err.msg()) }
	mut found := StoreProfile{}
	mut ok := false
	for p in cat.profiles {
		if p.id == id {
			found = p
			ok = true
			break
		}
	}
	if !ok {
		return fail_result(cmd, 'unknown store profile: ${id}')
	}
	snap := detect_installed_snapshot()
	pol := load_store_policy()
	mut oss_views := []StoreAppView{}
	mut prop_views := []StoreAppView{}
	mut installed_count := 0
	for aid in found.apps {
		if a := find_catalog_app(cat, aid) {
			v := build_app_view(a, snap, pol)
			if v.installed {
				installed_count++
			}
			oss_views << v
		}
	}
	for aid in found.proprietary_opt_in {
		if a := find_catalog_app(cat, aid) {
			v := build_app_view(a, snap, pol)
			if v.installed {
				installed_count++
			}
			prop_views << v
		}
	}
	total := oss_views.len + prop_views.len
	detail := {
		'id':               json2.Any(found.id)
		'name':             json2.Any(found.name)
		'name_es':          json2.Any(found.name_es)
		'description':      json2.Any(found.description)
		'description_es':   json2.Any(found.description_es)
		'apps':             json2.decode[json2.Any](json2.encode(oss_views, escape_unicode: true)) or {
			json2.Any('')
		}
		'proprietaryOptIn': json2.decode[json2.Any](json2.encode(prop_views, escape_unicode: true)) or {
			json2.Any('')
		}
	}
	mut lines := ['${found.name} (${found.id}) — ${installed_count}/${total} installed']
	lines << '  Open-source apps (${oss_views.len}): ${found.apps.join(', ')}'
	lines << '  Proprietary opt-in (${prop_views.len}): ${found.proprietary_opt_in.join(', ')}'
	return ok_result(cmd, lines.join('\n'), {
		'id':              found.id
		'installed_count': installed_count.str()
		'total_count':     total.str()
		'profile':         json2.encode(detail, escape_unicode: true)
	})
}

pub fn store_installed_result(backend_filter string) CommandResult {
	cmd := 'store installed'
	cat := load_app_catalog() or { return fail_result(cmd, err.msg()) }
	snap := detect_installed_snapshot()
	pol := load_store_policy()

	mut catalog_matches := []StoreAppView{}
	mut matched_pacman := []string{}
	mut matched_flatpak := []string{}
	mut matched_appimage := []string{}
	mut matched_webapp := []string{}

	for a in cat.apps {
		inst, via := app_install_status(a, snap)
		if !inst {
			continue
		}
		if backend_filter.len > 0 && via != backend_filter {
			continue
		}
		catalog_matches << build_app_view(a, snap, pol)
		for s in a.sources {
			match s.backend {
				'arch_native', 'vendor_repo', 'aur' { matched_pacman << s.package_id }
				'flatpak' { matched_flatpak << s.package_id }
				'appimage' { matched_appimage << a.id }
				'webapp' { matched_webapp << a.id }
				else {}
			}
		}
	}

	mut external := []map[string]string{}
	if backend_filter.len == 0 || backend_filter == 'arch_native' {
		for p in snap.pacman_pkgs {
			if p !in matched_pacman {
				external << {
					'backend': 'arch_native'
					'id':      p
				}
			}
		}
	}
	if backend_filter.len == 0 || backend_filter == 'flatpak' {
		for f in snap.flatpak_ids {
			if f !in matched_flatpak {
				external << {
					'backend': 'flatpak'
					'id':      f
				}
			}
		}
	}
	if backend_filter.len == 0 || backend_filter == 'appimage' {
		for ai in snap.appimages {
			if ai.id !in matched_appimage {
				external << {
					'backend': 'appimage'
					'id':      ai.id
				}
			}
		}
	}
	if backend_filter.len == 0 || backend_filter == 'webapp' {
		for wa in snap.webapps {
			if wa.id !in matched_webapp {
				external << {
					'backend': 'webapp'
					'id':      wa.id
				}
			}
		}
	}

	mut lines := ['Installed catalog apps (${catalog_matches.len}):']
	for v in catalog_matches {
		lines << '  ${v.id:-26s}  [${v.installed_via}]  ${v.name}'
	}
	lines << 'External non-catalog packages/apps: ${external.len}'
	return ok_result(cmd, lines.join('\n'), {
		'count':          catalog_matches.len.str()
		'external_count': external.len.str()
		'apps':           json2.encode(catalog_matches, escape_unicode: true)
		'external_apps':  json2.encode(external, escape_unicode: true)
	})
}
