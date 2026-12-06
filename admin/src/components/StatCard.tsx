import { Card } from "antd";

export function StatCard({
  label,
  value,
  foot,
  accent,
}: {
  label: React.ReactNode;
  value: React.ReactNode;
  foot?: React.ReactNode;
  accent?: string;
}) {
  return (
    <Card className="stat-card" variant="borderless">
      <div className="stat-label">{label}</div>
      <div className="stat-value" style={accent ? { color: accent } : undefined}>
        {value}
      </div>
      {foot ? <div className="stat-foot">{foot}</div> : null}
    </Card>
  );
}
