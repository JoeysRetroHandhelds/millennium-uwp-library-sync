import {
	Millennium,
	definePlugin,
	IconsModule,
} from '@steambrew/client';
import React  from 'react';
import { UWPLibrarySync } from 'ipc';
import SettingsContent from 'SettingsUI';
import { startStorePanel } from 'storePanel';

// setup evemts
Millennium.exposeObj?.({ UWPLibrarySync });

// yeet plugin
export default definePlugin(() => {
	startStorePanel();

	return {
		title: 'UWP & XBOX Library Sync',
		icon: <IconsModule.Settings />,
		content: <SettingsContent />
	};
});