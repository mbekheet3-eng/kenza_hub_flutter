
DROP POLICY IF EXISTS "Participants can send messages as themselves" ON public.messages;

CREATE POLICY "Participants can send messages as themselves"
ON public.messages
FOR INSERT
TO authenticated
WITH CHECK (
  sender_id = (SELECT auth.uid())
  AND (
    EXISTS (
      SELECT 1
      FROM public.conversations c
      JOIN public.products p
        ON p.id = c.product_id
       AND p.owner_id = c.seller_id
      WHERE c.id = messages.conversation_id
        AND c.seller_id = (SELECT auth.uid())
    )
    OR
    EXISTS (
      SELECT 1
      FROM public.conversations c
      JOIN public.products p
        ON p.id = c.product_id
       AND p.owner_id = c.seller_id
      JOIN public.profiles buyer
        ON buyer.id = c.buyer_id
      WHERE c.id = messages.conversation_id
        AND c.buyer_id = (SELECT auth.uid())
        AND (
          p.audience = 'all'
          OR (p.audience = 'women_only' AND buyer.gender = 'female')
          OR (p.audience = 'men_only' AND buyer.gender = 'male')
        )
    )
  )
);
