import { describe, it, expect, beforeEach, TestType } from '@ohos/hypium';
import { IntelligenceItem, IntelligenceCategory } from '../../../main/ets/models/IntelligenceItem';

export default function testIntelligenceItem() {
  describe('IntelligenceItemTests', () => {
    let item: IntelligenceItem;

    beforeEach(() => {
      item = new IntelligenceItem();
      item.id = 1;
      item.category = IntelligenceCategory.MENTION_ME;
      item.summary = '张三@你：下午开会';
      item.timestamp = Date.now();
    });

    it('should create item with correct properties', TestType.FUNCTION, () => {
      expect(item.id).assertEqual(1);
      expect(item.category).assertEqual(IntelligenceCategory.MENTION_ME);
      expect(item.summary).assertEqual('张三@你：下午开会');
    });

    it('should default to IGNORE category', TestType.FUNCTION, () => {
      const newItem = new IntelligenceItem();
      expect(newItem.category).assertEqual(IntelligenceCategory.IGNORE);
      expect(newItem.isRead).assertFalse();
      expect(newItem.isCompleted).assertFalse();
    });
  });
}
