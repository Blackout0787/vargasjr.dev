import { CadetAssistant } from "@/components/cadet-assistant";

export default function AccountPage() {
  // The same embedded shell as /admin/assistant — react-router's basename
  // /admin resolves /admin/account/* to the shell's /account/* routes, so
  // the frame's host-navigation requests (the web bundle's "Manage
  // Assistant") land on the account surface instead of a 404.
  return <CadetAssistant />;
}
