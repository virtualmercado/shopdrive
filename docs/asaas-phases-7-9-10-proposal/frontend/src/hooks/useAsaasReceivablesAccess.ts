import { useQuery } from "@tanstack/react-query";
import { useMerchantStore } from "@/hooks/useMerchantStore";

/** Whether the merchant has the Contas a Receber section. Decided by the server; closed on loading, error or delegated mode. */
export function useAsaasReceivablesAccess() {
  const { storeId, client, delegated, loading } = useMerchantStore();
  const { data } = useQuery({
    queryKey: ["asaas-receivables-access", storeId],
    enabled: !!storeId && !delegated && !loading,
    staleTime: 5 * 60_000,
    queryFn: async () => {
      const { data, error } = await (client as any).rpc("get_my_asaas_receivables_access");
      return !error && data === true;
    },
  });
  return data === true;
}
