public class RebateTraceTypes {
    public class TracePath {
        @AuraEnabled public Integer pathIndex;
        @AuraEnabled public List<TraceStep> steps;
        @AuraEnabled public Decimal calculatedRebateAmount;
        @AuraEnabled public Id opportunityId;
        @AuraEnabled public String opportunityName;
        /** Populated when the path includes RebateMemberProductAggregate and Rebate_Attributes__c is readable. */
        @AuraEnabled public String rebateAggregateAttributes;
        /** Payout source (ProgramRebateTypPayoutSrc) for full paths; used for workbench row identity. */
        @AuraEnabled public Id payoutSourceId;
    }

    public class TraceStep {
        @AuraEnabled public Integer stepOrder;
        @AuraEnabled public String objectLabel;
        @AuraEnabled public String objectApiName;
        @AuraEnabled public Id recordId;
        @AuraEnabled public String recordName;
        @AuraEnabled public Decimal rebateAmount;
    }

    /** Picklist-style option for program and period comboboxes. */
    public class OptionRow {
        @AuraEnabled public String value;
        @AuraEnabled public String label;

        public OptionRow(Id valueId, String labelText) {
            this.value = valueId == null ? null : String.valueOf(valueId);
            this.label = labelText;
        }
    }

    /** One trace path in a payout-period context with stable selection keys. */
    public class PeriodTraceRow {
        @AuraEnabled public String rowKey;
        @AuraEnabled public Id rebateProgramMemberId;
        @AuraEnabled public String rebateProgramMemberName;
        @AuraEnabled public Id rebateProgramMemberPayoutId;
        @AuraEnabled public Boolean adjustmentEligible;
        @AuraEnabled public TracePath path;
    }
}
