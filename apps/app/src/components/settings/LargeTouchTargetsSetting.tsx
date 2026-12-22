import { useAtom } from "jotai";
import { useTouchInput } from "@bb/shared-ui/hooks/use-pointer-coarse";
import { SettingsWithControl } from "@bb/shared-ui/settings-section";
import { Switch } from "@bb/shared-ui/switch";
import { largeTouchTargetsAtom } from "@/lib/large-touch-targets";

const LARGE_TOUCH_TARGETS_SETTING_LABEL = "Larger touch targets";

export function LargeTouchTargetsSetting() {
  const [largeTouchTargets, setLargeTouchTargets] = useAtom(
    largeTouchTargetsAtom,
  );
  const isTouchInput = useTouchInput();
  if (!isTouchInput) return null;

  return (
    <SettingsWithControl
      label={LARGE_TOUCH_TARGETS_SETTING_LABEL}
      description="Make buttons and rows bigger and space them out on this device. Use it on Apple Vision Pro, where you point with your eyes."
    >
      <Switch
        checked={largeTouchTargets}
        onCheckedChange={setLargeTouchTargets}
        aria-label={LARGE_TOUCH_TARGETS_SETTING_LABEL}
      />
    </SettingsWithControl>
  );
}
