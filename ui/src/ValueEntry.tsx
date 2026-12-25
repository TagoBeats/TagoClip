// Type-in field for a knob's readout: opened by a double click on the number,
// Enter applies, Escape or clicking elsewhere leaves the value alone.

import { useEffect, useRef, useState } from "react";
import { releaseFocusSoon } from "./bridge";
import { parseEntry, type ParamSpec } from "./params";

export default function ValueEntry({
  spec,
  value,
  onCommit,
  onClose,
}: {
  spec: ParamSpec;
  value: number;
  onCommit: (v: number) => void;
  onClose: () => void;
}) {
  // Start from the number on screen without its unit; OFF starts empty.
  const [text, setText] = useState(() =>
    spec.fmt(value).replace(/\u2212/g, "-").replace(/[^\d.+-]/g, "")
  );
  const ref = useRef<HTMLInputElement>(null);
  useEffect(() => {
    ref.current?.focus();
    ref.current?.select();
    // Closing the field gives the keyboard back to the DAW.
    return releaseFocusSoon;
  }, []);

  const onKeyDown = (e: React.KeyboardEvent) => {
    e.stopPropagation();
    if (e.key === "Escape") return onClose();
    if (e.key !== "Enter") return;
    if (text.trim() === "") return onClose();
    const v = parseEntry(spec, text);
    if (v === null) return ref.current?.select(); // not a number: stay open, ready to retype
    onCommit(v);
    onClose();
  };

  return (
    <input
      ref={ref}
      className="value-entry"
      type="text"
      spellCheck={false}
      autoComplete="off"
      aria-label={spec.label}
      value={text}
      onChange={(e) => setText(e.target.value)}
      onKeyDown={onKeyDown}
      onBlur={onClose}
      // The knob underneath must not start a drag or reset from in here.
      onPointerDown={(e) => e.stopPropagation()}
      onDoubleClick={(e) => e.stopPropagation()}
    />
  );
}
