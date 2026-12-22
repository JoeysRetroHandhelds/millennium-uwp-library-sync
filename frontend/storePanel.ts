import { Millennium, appDetailsClasses, basicAppDetailsSectionStylerClasses } from '@steambrew/client';
import { loadStoreInfo } from 'ipc';
import { StoreInfo } from 'types';

const PANEL_ID = 'uwp-library-sync-store';
const STYLE_ID = 'uwp-library-sync-store-styles';
const GAME_ROUTE = '/library/app/:appid';
const GAMEPAD_UI_MODE = 4;
const RETRY_DELAY_MS = 15000;

// Steam gives non-Steam shortcuts ids with the top bit set, so real Steam games never reach the backend.
const FIRST_SHORTCUT_ID = 0x80000000;

const STYLES = `
#${PANEL_ID} { margin: 16px 24px; padding: 16px; border-radius: 4px; background: rgba(14, 20, 27, 0.6); color: #c6d4df; font-size: 14px; line-height: 1.45; }
#${PANEL_ID} .uls-description { margin: 0 0 12px; color: #ffffff; }
#${PANEL_ID} .uls-facts { display: flex; flex-wrap: wrap; gap: 6px 24px; margin-bottom: 12px; }
#${PANEL_ID} .uls-label { margin-right: 6px; color: #8f98a0; }
#${PANEL_ID} .uls-shots { display: flex; gap: 8px; margin-bottom: 12px; overflow-x: auto; }
#${PANEL_ID} .uls-shots img { height: 124px; aspect-ratio: 16 / 9; object-fit: cover; border-radius: 3px; cursor: pointer; }
#${PANEL_ID} .uls-links { display: flex; flex-wrap: wrap; gap: 8px; }
#${PANEL_ID} button { padding: 7px 14px; border: 0; border-radius: 2px; background: rgba(103, 193, 245, 0.2); color: #67c1f5; font: inherit; cursor: pointer; }
#${PANEL_ID} button:hover { background: #67c1f5; color: #ffffff; }
`;

let gamepadAppId: number | null = null;

function openInSteam(url: string) {
	const steamUrl = `steam://openurl/${url}`;
	const client = SteamClient as any;
	if (client?.URL?.ExecuteSteamURL) client.URL.ExecuteSteamURL(steamUrl);
	else window.open(steamUrl);
}

function currentAppId(isGamepadUI: boolean): number | null {
	if (isGamepadUI) return gamepadAppId;
	const path: unknown = (window as any).MainWindowBrowserManager?.m_lastLocation?.pathname;
	const match = typeof path === 'string' ? path.match(/\/app\/(\d+)/) : null;
	return match ? Number(match[1]) : null;
}

function byClass(doc: Document, className: string | undefined): Element | null {
	return className ? doc.querySelector(`.${CSS.escape(className)}`) : null;
}

// Goes between the play bar and the rest of the game's details.
function mountPanel(doc: Document, panel: HTMLElement): boolean {
	const details = byClass(doc, (basicAppDetailsSectionStylerClasses as any)?.AppDetailsContainer);
	if (details?.parentElement) {
		details.parentElement.insertBefore(panel, details);
		return true;
	}
	const overview = byClass(doc, appDetailsClasses?.AppDetailsOverviewPanel);
	overview?.appendChild(panel);
	return !!overview;
}

function element<K extends keyof HTMLElementTagNameMap>(doc: Document, tag: K, className?: string, text?: string) {
	const node = doc.createElement(tag);
	if (className) node.className = className;
	if (text) node.textContent = text;
	return node;
}

// The store API escapes characters such as & in its descriptions.
function decodeEntities(text: string): string {
	return new DOMParser().parseFromString(text, 'text/html').documentElement.textContent ?? '';
}

function buildPanel(doc: Document, appId: number, info: StoreInfo): HTMLElement {
	const panel = element(doc, 'div');
	panel.id = PANEL_ID;
	panel.dataset.appid = String(appId);

	if (info.description) {
		panel.appendChild(element(doc, 'p', 'uls-description', decodeEntities(info.description)));
	}

	const facts: [string, string][] = [
		['Reviews', info.reviews ? `${info.reviews.label} (${info.reviews.percent}% of ${info.reviews.count.toLocaleString()})` : ''],
		['Released', info.release_date],
		['Developer', info.developers.join(', ')],
		['Publisher', info.publishers.join(', ')],
		['Genres', info.genres.join(', ')],
	];
	const factRow = element(doc, 'div', 'uls-facts');
	for (const [label, value] of facts) {
		if (!value) continue;
		const fact = element(doc, 'div');
		fact.append(element(doc, 'span', 'uls-label', label), element(doc, 'span', undefined, value));
		factRow.appendChild(fact);
	}
	panel.appendChild(factRow);

	if (info.screenshots.length > 0) {
		const shots = element(doc, 'div', 'uls-shots');
		for (const shot of info.screenshots) {
			const image = element(doc, 'img');
			image.src = shot.thumbnail;
			image.alt = 'Screenshot';
			image.addEventListener('click', () => openInSteam(shot.full));
			image.addEventListener('error', () => image.remove());
			shots.appendChild(image);
		}
		panel.appendChild(shots);
	}

	const links = element(doc, 'div', 'uls-links');
	const community = `https://steamcommunity.com/app/${info.steam_appid}`;
	const targets: [string, string][] = [
		['Store page', `https://store.steampowered.com/app/${info.steam_appid}/`],
		['Guides', `${community}/guides/`],
		['Discussions', `${community}/discussions/`],
	];
	for (const [label, url] of targets) {
		const button = element(doc, 'button', undefined, label);
		button.addEventListener('click', () => openInSteam(url));
		links.appendChild(button);
	}
	panel.appendChild(links);

	return panel;
}

function watchWindow(doc: Document, isGamepadUI: boolean) {
	if (doc.getElementById(STYLE_ID)) return;
	const style = element(doc, 'style', undefined, STYLES);
	style.id = STYLE_ID;
	doc.head.appendChild(style);

	const loaded = new Map<number, StoreInfo | null>();
	const loading = new Set<number>();
	let scheduled = false;

	const update = () => {
		scheduled = false;
		const appId = currentAppId(isGamepadUI);
		const panel = doc.getElementById(PANEL_ID);
		if (panel && panel.dataset.appid === String(appId)) return;
		panel?.remove();
		if (appId === null || appId < FIRST_SHORTCUT_ID) return;

		const info = loaded.get(appId);
		if (info) {
			mountPanel(doc, buildPanel(doc, appId, info));
		} else if (info === undefined && !loading.has(appId)) {
			loading.add(appId);
			loadStoreInfo(appId)
				.catch((err) => {
					// The backend may still be starting, so allow another attempt later.
					console.error('Failed to load store info:', err);
					setTimeout(() => {
						loaded.delete(appId);
						schedule();
					}, RETRY_DELAY_MS);
					return null;
				})
				.then((result) => {
					loading.delete(appId);
					loaded.set(appId, result);
					schedule();
				});
		}
	};

	// Steam redraws often, so many changes are handled as one update.
	const schedule = () => {
		if (scheduled) return;
		scheduled = true;
		setTimeout(update, 100);
	};

	new MutationObserver(schedule).observe(doc.body, { childList: true, subtree: true });
	schedule();
}

// Big Picture doesn't expose its current page, so note the game each time Steam draws one.
function trackGamepadGame() {
	const router = (window as any).__ROUTER_HOOK_INSTANCE;
	router?.addPatch?.(GAME_ROUTE, (route: any) => {
		const props = route?.children?.props;
		const render = props?.renderFunc;
		if (typeof render === 'function') {
			props.renderFunc = (...args: unknown[]) => {
				const result = render(...args);
				const appId = result?.props?.children?.props?.overview?.appid;
				if (typeof appId === 'number') gamepadAppId = appId;
				return result;
			};
		}
		return route;
	}, GAMEPAD_UI_MODE);
}

export function startStorePanel() {
	try {
		trackGamepadGame();
	} catch (err) {
		console.error('Store panel is unavailable in Big Picture:', err);
	}

	Millennium.AddWindowCreateHook?.((context: any) => {
		const name: unknown = context?.m_strName;
		const doc: Document | undefined = context?.m_popup?.document;
		if (typeof name !== 'string' || !name.startsWith('SP ') || !doc?.body) return;
		watchWindow(doc, name.includes('BPM'));
	});
}
